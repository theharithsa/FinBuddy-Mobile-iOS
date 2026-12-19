import SwiftUI
import DynatraceSessionReplay
import PhotosUI
import Vision
import PDFKit
import ImageIO
import UniformTypeIdentifiers
import AVFoundation

struct ReceiptHints: Equatable {
    var name = ""
    var category = ""
    var app = ""
    var date: String?
    var total: Int?

    static func parse(_ text: String) -> ReceiptHints {
        let lines = text.components(separatedBy:.newlines).map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let lower = text.lowercased()
        var hints = ReceiptHints()
        hints.name = lines.prefix(5).first {
            $0.rangeOfCharacter(from:.letters) != nil && $0.count <= 80 &&
            $0.range(of:#"(?i)(invoice|receipt|gstin|tax |order id|bill no|total|amount|^\d)"#,options:.regularExpression) == nil
        } ?? ""
        let categories = [("Food & Dining",["café","cafe","restaurant","udupi","biryani","swiggy","zomato","kitchen"]),
                          ("Transportation",["petrol","diesel","fuel","uber","ola cabs"]),
                          ("Shopping",["mart","supermarket","grocery","amazon"]),
                          ("Health & Medical",["medical","pharmacy","hospital"]),
                          ("Bills & Utilities",["electricity","broadband","utilities"])]
        hints.category = categories.first { entry in entry.1.contains { lower.contains($0) } }?.0 ?? ""
        hints.app = ["Google Pay","PhonePe","UPI","Credit card","Debit card","Cash"].first { lower.contains($0.lowercased()) } ?? ""
        if let range = text.range(of:#"\b(?:\d{1,2}[./-]\d{1,2}[./-]\d{4}|\d{4}[./-]\d{1,2}[./-]\d{1,2})\b"#,options:.regularExpression) {
            let p = text[range].split(whereSeparator:{ !$0.isNumber }).compactMap { Int($0) }
            if p.count == 3 {
                let iso = String(format:"%04d-%02d-%02d",p[0] > 31 ? p[0] : p[2],p[1],p[0] > 31 ? p[2] : p[0])
                if Day.key(Day.date(iso)) == iso && iso <= Day.today { hints.date = iso }
            }
        }
        var priority = -1
        for (i,line) in lines.enumerated() {
            let s = line.lowercased()
            if ["subtotal","sub total","sub-total","taxable","discount","total tax","total qty","total items","total gst"].contains(where:s.contains) { continue }
            let rank = ["amount paid","net payable","amount payable","grand total","net amount","total paid","total payable","to pay"].contains(where:s.contains) ? 2 : s.contains("total") ? 1 : -1
            guard rank >= 0, rank >= priority else { continue }
            let pattern = #"[0-9][0-9,]*(?:\.[0-9]{1,2})?(?=\s*(?:/-|INR|Rs\.?)?\s*$)"#
            var candidate = line
            if candidate.rangeOfCharacter(from:.decimalDigits) == nil && i+1 < lines.count {
                candidate = lines[i+1]
                if candidate.range(of:#"^(?:₹|INR|Rs\.?)?\s*[0-9]"#,options:.regularExpression) == nil { continue }
            }
            if let range = candidate.range(of:pattern,options:[.regularExpression,.caseInsensitive]),
               let amount = INR.parse(String(candidate[range])), amount > 0 {
                priority = rank
                hints.total = amount
            }
        }
        return hints
    }
}

enum ReceiptReader {
    static func prepare(_ data:Data) async throws -> (Receipt,ReceiptHints) {
        guard data.count <= 5_000_000 else { throw Feedback("Choose a file smaller than 5 MB.") }
        var text = ""
        let receipt: Receipt
        if data.starts(with:Data("%PDF".utf8)) {
            guard let pdf = PDFDocument(data:data), !pdf.isLocked, pdf.pageCount > 0 else { throw Feedback("Choose an unlocked PDF.") }
            for index in 0..<min(5,pdf.pageCount) {
                guard let page = pdf.page(at:index) else { continue }
                var pageText = page.string ?? ""
                if pageText.count < 15, let image = page.thumbnail(of:CGSize(width:1400,height:2000),for:.mediaBox).cgImage {
                    pageText = recognize(image)
                }
                text += "\n"+pageText
            }
            receipt = Receipt(name:"Receipt.pdf",type:"application/pdf",bytes:data)
        } else {
            let options = [kCGImageSourceThumbnailMaxPixelSize as String:2200,
                           kCGImageSourceCreateThumbnailFromImageAlways as String:true,
                           kCGImageSourceCreateThumbnailWithTransform as String:true] as [String:Any]
            guard let source = CGImageSourceCreateWithData(data as CFData,nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary),
                  let bytes = UIImage(cgImage:image).jpegData(compressionQuality:0.85) else { throw Feedback("Choose a readable photo or PDF.") }
            text = recognize(image)
            receipt = Receipt(name:"Receipt.jpg",type:"image/jpeg",bytes:bytes)
        }
        return (receipt,ReceiptHints.parse(text))
    }
    static func recognize(_ image:CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        try? VNImageRequestHandler(cgImage:image,options:[:]).perform([request])
        return request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator:"\n") ?? ""
    }
}

struct ReceiptControl: View {
    @Environment(Store.self) var store
    @Binding var r: Record
    @Binding var digits: String
    @Binding var scanning: Bool
    @Binding var reviewed: Bool
    @State private var camera = false
    @State private var files = false
    @State private var photo = false
    @State private var selection: PhotosPickerItem?
    @State private var preview: Receipt?
    @State private var status: String?
    var body: some View {
        Section {
            if scanning { HStack { ProgressView(); Text("Reading your bill…") } }
            else if r.receipt != nil || r.hasReceipt {
                Button("View receipt",systemImage:"doc.text.fill") {
                    if let data = r.receipt { Monitoring.open(.receipt); preview = data }
                    else {
                        Task {
                            do { preview = try await Monitoring.measure(.download) { try await store.account?.download(r) } }
                            catch { status = error.localizedDescription }
                        }
                    }
                }
                if r.receipt != nil && !store.readOnly {
                    Button("Remove attachment",role:.destructive) { Monitoring.tap("Remove receipt"); r.receipt = nil; status = nil; reviewed = false }
                }
            } else if !store.readOnly {
                Menu {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button("Camera",systemImage:"camera") {
                            Task {
                                Monitoring.tap("Open receipt camera")
                                if await AVCaptureDevice.requestAccess(for:.video) { camera = true }
                                else { status = "Allow camera access in Settings or choose a file." }
                            }
                        }
                    }
                    Button("Choose photo",systemImage:"photo") { Monitoring.tap("Choose receipt photo"); photo = true }
                    Button("Photo or PDF in Files",systemImage:"folder") { Monitoring.tap("Choose receipt file"); files = true }
                } label: {
                    HStack(spacing:12) {
                        Image(systemName: reviewed ? "checkmark.circle" : "doc.viewfinder").font(.title2).foregroundStyle(accent)
                        VStack(alignment:.leading,spacing:3) {
                            Text(reviewed ? "Scan another bill" : "Scan a bill").font(.headline).foregroundStyle(ink)
                            Text("Photo or PDF").font(.footnote).foregroundStyle(subtle)
                        }
                        Spacer()
                        Image(systemName:"chevron.right").font(.footnote.bold())
                    }.padding(.vertical,5)
                }
            }
        } footer: {
            if let status { Text(status) }
            else if !store.canAttach && !r.hasReceipt { Text("Scans fill in details on this iPhone. This profile is read-only.") }
        }
        .fileImporter(isPresented:$files,allowedContentTypes:[.image,.pdf]) { result in
            guard case let .success(url) = result else { return }
            let opened = url.startAccessingSecurityScopedResource()
            defer { if opened { url.stopAccessingSecurityScopedResource() } }
            do {
                if (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0) > 5_000_000 { throw Feedback("Choose a file smaller than 5 MB.") }
                scan(try Data(contentsOf:url))
            } catch { status = error.localizedDescription }
        }
        .photosPicker(isPresented:$photo,selection:$selection,matching:.images)
        .onChange(of:selection) { _,item in
            guard let item else { return }
            Task {
                if let bytes = try? await item.loadTransferable(type:Data.self) { scan(bytes) }
                else { status = "Couldn’t open this photo. Try a different file." }
                selection = nil
            }
        }
        .fullScreenCover(isPresented:$camera) { Camera { bytes in camera = false; if let bytes { scan(bytes) } }.sensitivePresentation().ignoresSafeArea() }
        .sheet(isPresented:Binding(get:{ preview != nil },set:{ if !$0 { preview = nil } })) {
            if let preview {
                NavigationStack {
                    Group {
                        if preview.type == "application/pdf" { ReceiptPDF(bytes:preview.bytes) }
                        else if let image = UIImage(data:preview.bytes) { Image(uiImage:image).resizable().scaledToFit() }
                        else { Text("Can’t display this receipt.") }
                    }.sensitivePresentation().navigationTitle("Receipt").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Done") { self.preview = nil } }
                }
            }
        }
    }
    private func scan(_ data: Data) {
        scanning = true
        let initialDate = r.date
        Task {
            defer { scanning = false }
            do {
                let (file,hints) = try await Monitoring.measure(.scan) { try await ReceiptReader.prepare(data) }
                if store.canAttach { r.receipt = file }
                if r.name.isEmpty { r.name = hints.name }
                if digits.isEmpty, let n = hints.total { digits = INR.digits(n) }
                if r.category.isEmpty && store.book.categories.contains(hints.category) { r.category = hints.category }
                if r.app.isEmpty { r.app = hints.app }
                if let date = hints.date, r.date == initialDate, initialDate == Day.today { r.date = date }
                reviewed = true
                status = hints.total == nil ? "Couldn’t read a final total. Enter it and check the other fields." : "Check the suggested details before saving."
                if !store.canAttach { status = (status ?? "") + " The file won’t be uploaded." }
            } catch { status = error.localizedDescription }
        }
    }
}

private struct ReceiptPDF: UIViewRepresentable {
    let bytes: Data
    func makeUIView(context:Context) -> PDFView {
        let view = PDFView()
        view.accessibilityIdentifier = "data-dtrum-mask"
        view.document = PDFDocument(data:bytes)
        view.autoScales = true
        return view
    }
    func updateUIView(_ view:PDFView,context:Context) {}
}
private struct Camera: UIViewControllerRepresentable {
    let finish: (Data?) -> Void
    func makeCoordinator() -> Handler { Handler(finish:finish) }
    func makeUIViewController(context:Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera
        controller.view.accessibilityIdentifier = "data-dtrum-mask"
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller:UIImagePickerController,context:Context) {}
    final class Handler: NSObject, UIImagePickerControllerDelegate,UINavigationControllerDelegate {
        let finish: (Data?) -> Void
        init(finish:@escaping (Data?) -> Void) { self.finish = finish }
        func imagePickerControllerDidCancel(_ picker:UIImagePickerController) { finish(nil) }
        func imagePickerController(_ picker:UIImagePickerController,didFinishPickingMediaWithInfo info:[UIImagePickerController.InfoKey:Any]) {
            finish((info[.originalImage] as? UIImage)?.jpegData(compressionQuality:0.73))
        }
    }
}
