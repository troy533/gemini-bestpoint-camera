import SwiftUI
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

struct EditorView: View {
    let image: UIImage
    var onSaved: (UIImage) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss

    @State private var filterIndex = 0
    @State private var frameIndex = 0
    @State private var baseImage: UIImage?
    @State private var preview: UIImage?
    @State private var thumbs: [UIImage] = []
    @State private var showSaved = false

    private let filterNames = ["Original", "CLEAN", "HARBOR", "DUSK", "RELIC"]
    private let frameNames = ["None", "White", "Paper", "Specs", "Date"]
    private let yellow = Color(red: 1.0, green: 0.78, blue: 0.10)
    private let bg = Color(white: 0.045)
    private static let ciContext = CIContext()

    var body: some View {
        ZStack {
            bg.ignoresSafeArea()
            VStack(spacing: 10) {
                Group {
                    if let p = preview {
                        Image(uiImage: p)
                            .resizable()
                            .scaledToFit()
                    } else {
                        Color.clear
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 34)
                .padding(.top, 6)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(0..<filterNames.count, id: \.self) { i in
                            VStack(spacing: 6) {
                                Group {
                                    if i < thumbs.count {
                                        Image(uiImage: thumbs[i])
                                            .resizable()
                                            .scaledToFill()
                                    } else {
                                        Color(white: 0.15)
                                    }
                                }
                                .frame(width: 58, height: 58)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(filterIndex == i ? yellow : Color.clear, lineWidth: 2)
                                )
                                Text(filterNames[i])
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(filterIndex == i ? .white : Color(white: 0.5))
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                filterIndex = i
                                render()
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                }

                HStack(spacing: 18) {
                    ForEach(0..<frameNames.count, id: \.self) { i in
                        VStack(spacing: 6) {
                            FrameSwatch(index: i, selected: frameIndex == i)
                            Text(frameNames[i])
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(frameIndex == i ? yellow : Color(white: 0.5))
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            frameIndex = i
                            render()
                        }
                    }
                }

                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 44, height: 44)
                            .background(Color(white: 0.13))
                            .clipShape(Circle())
                    }
                    Spacer()
                    Button {
                        save()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark")
                            Text("Save")
                        }
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.black)
                        .frame(width: 130, height: 46)
                        .background(yellow)
                        .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 26)
                .padding(.bottom, 6)
            }

            if showSaved {
                VStack {
                    Spacer()
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(Color(red: 0.30, green: 0.86, blue: 0.45))
                        Text("Saved to library")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(Color(white: 0.18))
                    .clipShape(Capsule())
                    .padding(.bottom, 90)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { setup() }
    }

    // MARK: - Pipeline

    private func setup() {
        let small = resized(image, maxSide: 2400)
        let base = normalized(small)
        baseImage = base
        var arr: [UIImage] = []
        let tiny = normalized(resized(image, maxSide: 160))
        for i in 0..<filterNames.count {
            arr.append(applyFilter(tiny, i))
        }
        thumbs = arr
        render()
    }

    private func render() {
        guard let base = baseImage else { return }
        let filtered = applyFilter(base, filterIndex)
        preview = applyFrame(filtered, frameIndex)
    }

    private func save() {
        guard let p = preview else { return }
        UIImageWriteToSavedPhotosAlbum(p, nil, nil, nil)
        onSaved(p)
        withAnimation(.easeInOut(duration: 0.2)) { showSaved = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            dismiss()
        }
    }

    private func resized(_ img: UIImage, maxSide: CGFloat) -> UIImage {
        let w = img.size.width
        let h = img.size.height
        let m = max(w, h)
        if m <= maxSide { return img }
        let s = maxSide / m
        let size = CGSize(width: w * s, height: h * s)
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in
            img.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private func normalized(_ img: UIImage) -> UIImage {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        let size = img.size
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in
            img.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private func applyFilter(_ img: UIImage, _ index: Int) -> UIImage {
        guard index > 0, let ci = CIImage(image: img) else { return img }
        var out = ci
        switch index {
        case 1:
            let f = CIFilter.colorControls()
            f.inputImage = ci
            f.saturation = 0.82
            f.contrast = 1.08
            f.brightness = 0.03
            if let o = f.outputImage { out = o }
        case 2:
            let f = CIFilter.photoEffectProcess()
            f.inputImage = ci
            if let o = f.outputImage { out = o }
        case 3:
            let t = CIFilter.photoEffectTransfer()
            t.inputImage = ci
            let v = CIFilter.vignette()
            v.inputImage = t.outputImage ?? ci
            v.intensity = 0.55
            v.radius = 1.6
            if let o = v.outputImage { out = o }
        case 4:
            let s = CIFilter.sepiaTone()
            s.inputImage = ci
            s.intensity = 0.75
            let c = CIFilter.colorControls()
            c.inputImage = s.outputImage ?? ci
            c.saturation = 0.8
            c.contrast = 1.1
            if let o = c.outputImage { out = o }
        default:
            break
        }
        guard let cg = EditorView.ciContext.createCGImage(out, from: ci.extent) else { return img }
        return UIImage(cgImage: cg)
    }

    private func applyFrame(_ img: UIImage, _ index: Int) -> UIImage {
        if index == 0 { return img }
        let w = img.size.width
        let h = img.size.height
        let pad = w * 0.045
        let topPad = pad
        let bottomPad: CGFloat = (index == 3 || index == 4) ? pad * 2.4 : pad
        let canvas = CGSize(width: w + pad * 2, height: h + topPad + bottomPad)
        let bgColor: UIColor
        switch index {
        case 1: bgColor = .white
        case 2: bgColor = UIColor(red: 0.96, green: 0.94, blue: 0.88, alpha: 1)
        case 3: bgColor = .white
        default: bgColor = UIColor(white: 0.06, alpha: 1)
        }
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        return UIGraphicsImageRenderer(size: canvas, format: f).image { ctx in
            bgColor.setFill()
            ctx.fill(CGRect(origin: .zero, size: canvas))
            img.draw(in: CGRect(x: pad, y: topPad, width: w, height: h))
            let text: String
            switch index {
            case 3: text = "BESTPOINT  \u{2022}  " + dateText()
            case 4: text = dateText()
            default: text = ""
            }
            if !text.isEmpty {
                let fg: UIColor = index == 4 ? UIColor(red: 1.0, green: 0.62, blue: 0.15, alpha: 1) : UIColor(white: 0.2, alpha: 1)
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: pad * 0.62, weight: .semibold),
                    .foregroundColor: fg,
                    .kern: 1.2
                ]
                let s = NSAttributedString(string: text, attributes: attrs)
                let size = s.size()
                let x = index == 4 ? canvas.width - pad - size.width : pad
                let y = h + topPad + (bottomPad - size.height) / 2
                s.draw(in: CGRect(x: x, y: y, width: size.width, height: size.height))
            }
        }
    }

    private func dateText() -> String {
        let f = DateFormatter()
        f.dateFormat = "MMM d, yyyy"
        return f.string(from: Date()).uppercased()
    }
}

struct FrameSwatch: View {
    let index: Int
    let selected: Bool
    private let yellow = Color(red: 1.0, green: 0.78, blue: 0.10)

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4)
                .fill(outer)
                .frame(width: 26, height: 26)
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(white: 0.10))
                .frame(width: index == 4 ? 20 : 17, height: (index == 3 || index == 4) ? 15 : 17)
                .offset(y: (index == 3 || index == 4) ? -2 : 0)
            if index == 4 {
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color(red: 1.0, green: 0.62, blue: 0.15))
                    .frame(width: 6, height: 2)
                    .offset(x: 6, y: 9)
            }
        }
        .frame(width: 30, height: 30)
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(selected ? yellow : Color.clear, lineWidth: 2)
        )
    }

    private var outer: Color {
        switch index {
        case 0: return Color(white: 0.16)
        case 2: return Color(red: 0.96, green: 0.94, blue: 0.88)
        case 4: return Color(white: 0.05)
        default: return .white
        }
    }
}
