import SwiftUI
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

enum EditorAspect: String, CaseIterable, Identifiable {
    case r4x5 = "4:5"
    case r9x16 = "9:16"
    case r3x2 = "3:2"

    var id: String { rawValue }

    var ratio: CGFloat {
        switch self {
        case .r4x5: return 4.0 / 5.0
        case .r9x16: return 9.0 / 16.0
        case .r3x2: return 3.0 / 2.0
        }
    }
}

struct EditorView: View {
    let image: UIImage
    let focalMM: Double
    let zoomFactor: CGFloat
    var onSaved: (UIImage) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss

    @State private var presetIndex = 0
    @State private var frameIndex = 0
    @State private var aspect: EditorAspect = .r4x5
    @State private var showGrid = false
    @State private var exposure: Double = 0
    @State private var contrast: Double = 1
    @State private var stampEnabled = true
    @State private var stampText = "BESTPOINT"
    @State private var location = ""
    @State private var shareOriginal = false
    @State private var showShare = false
    @State private var shareItems: [Any] = []

    @State private var baseImage: UIImage?
    @State private var originalFull: UIImage?
    @State private var preview: UIImage?
    @State private var thumbs: [UIImage] = []
    @State private var showSaved = false
    @State private var renderToken = 0

    private let presetNames = ["None", "Warm", "B&W"]
    private let frameNames = ["None", "White", "Darkroom", "Polaroid"]
    private let yellow = Color(red: 1.0, green: 0.78, blue: 0.10)
    private let bg = Color(white: 0.045)
    private static let ciContext = CIContext()
    private let locationPresets = ["Tel Aviv", "Jerusalem", "New York", "London", "Paris", "Tokyo"]

    var body: some View {
        GeometryReader { geo in
            ZStack {
                bg.ignoresSafeArea()
                VStack(spacing: 8) {
                    previewBlock
                        .frame(height: geo.size.height * 0.40)
                        .padding(.horizontal, 28)
                        .padding(.top, 6)

                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 12) {
                            presetRow
                            frameRow
                            aspectRow
                            sliders
                            gridAndStampToggles
                            stampFields
                            shareRow
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 8)
                    }

                    bottomBar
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
        }
        .preferredColorScheme(.dark)
        .onAppear { setup() }
        .sheet(isPresented: $showShare) {
            ShareSheet(items: shareItems)
        }
    }

    // MARK: - Preview

    private var previewBlock: some View {
        GeometryReader { g in
            ZStack {
                if let p = preview {
                    let fitted = fitRect(imageSize: p.size, in: g.size)
                    Image(uiImage: p)
                        .resizable()
                        .scaledToFit()
                    if showGrid {
                        gridOverlay(rect: fitted)
                    }
                } else {
                    Color.clear
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
    }

    private func fitRect(imageSize: CGSize, in container: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(x: (container.width - w) / 2, y: (container.height - h) / 2, width: w, height: h)
    }

    private func gridOverlay(rect: CGRect) -> some View {
        Path { p in
            for i in 1...2 {
                let x = rect.minX + rect.width * CGFloat(i) / 3
                p.move(to: CGPoint(x: x, y: rect.minY))
                p.addLine(to: CGPoint(x: x, y: rect.maxY))
                let y = rect.minY + rect.height * CGFloat(i) / 3
                p.move(to: CGPoint(x: rect.minX, y: y))
                p.addLine(to: CGPoint(x: rect.maxX, y: y))
            }
        }
        .stroke(Color.white.opacity(0.6), lineWidth: 0.8)
        .allowsHitTesting(false)
    }

    // MARK: - Controls

    private var presetRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionLabel("Preset")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(0..<presetNames.count, id: \.self) { i in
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
                                    .stroke(presetIndex == i ? yellow : Color.clear, lineWidth: 2)
                            )
                            Text(presetNames[i])
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(presetIndex == i ? .white : Color(white: 0.5))
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            presetIndex = i
                            render()
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var frameRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionLabel("Frame")
            HStack(spacing: 16) {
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
                Spacer()
            }
        }
    }

    private var aspectRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionLabel("Aspect ratio")
            HStack(spacing: 10) {
                ForEach(EditorAspect.allCases) { opt in
                    let selected = aspect == opt
                    Button {
                        aspect = opt
                        render()
                    } label: {
                        Text(opt.rawValue)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(selected ? .black : Color(white: 0.75))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(selected ? yellow : Color(white: 0.12))
                            .clipShape(Capsule())
                    }
                }
                Spacer()
            }
        }
    }

    private var sliders: some View {
        VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    sectionLabel("Exposure")
                    Spacer()
                    Text(String(format: "%+.2f", exposure))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color(white: 0.6))
                }
                Slider(value: $exposure, in: -1...1)
                    .accentColor(yellow)
                    .onChange(of: exposure) { _ in render() }
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    sectionLabel("Contrast")
                    Spacer()
                    Text(String(format: "%.2f", contrast))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color(white: 0.6))
                }
                Slider(value: $contrast, in: 0.5...1.5)
                    .accentColor(yellow)
                    .onChange(of: contrast) { _ in render() }
            }
        }
        .padding(12)
        .background(Color(white: 0.09))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var gridAndStampToggles: some View {
        HStack(spacing: 14) {
            Toggle(isOn: $showGrid) {
                Label("Grid", systemImage: "grid")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
            }
            .toggleStyle(SwitchToggleStyle(tint: yellow))
            Toggle(isOn: $stampEnabled) {
                Label("Stamp", systemImage: "text.below.photo")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
            }
            .toggleStyle(SwitchToggleStyle(tint: yellow))
            .onChange(of: stampEnabled) { _ in render() }
        }
    }

    private var stampFields: some View {
        VStack(spacing: 8) {
            TextField("Bottom stamp text", text: $stampText)
                .textFieldStyle(.roundedBorder)
                .onChange(of: stampText) { _ in render() }
            HStack(spacing: 8) {
                TextField("Custom location", text: $location)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: location) { _ in render() }
                Menu {
                    ForEach(locationPresets, id: \.self) { loc in
                        Button(loc) {
                            location = loc
                            render()
                        }
                    }
                    Button("Clear") {
                        location = ""
                        render()
                    }
                } label: {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.black)
                        .frame(width: 40, height: 34)
                        .background(yellow)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            Text("Stamp shows: text, location, \(String(format: "%.0f", focalMM))mm, \(String(format: "%.1f", zoomFactor))x")
                .font(.system(size: 10))
                .foregroundColor(Color(white: 0.5))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var shareRow: some View {
        HStack(spacing: 10) {
            Picker("", selection: $shareOriginal) {
                Text("Framed").tag(false)
                Text("Original").tag(true)
            }
            .pickerStyle(SegmentedPickerStyle())
            .frame(width: 170)
            Button {
                share()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.up")
                    Text("Share")
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color(white: 0.16))
                .clipShape(Capsule())
            }
        }
    }

    private var bottomBar: some View {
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
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(Color(white: 0.5))
    }

    // MARK: - Pipeline

    private func setup() {
        let full = EditorView.normalized(EditorView.resized(image, maxSide: 2400))
        originalFull = full
        let base = EditorView.normalized(EditorView.resized(image, maxSide: 1400))
        baseImage = base
        let tiny = EditorView.normalized(EditorView.resized(image, maxSide: 160))
        var arr: [UIImage] = []
        for i in 0..<presetNames.count {
            arr.append(EditorView.applyPreset(tiny, i, ciContext: EditorView.ciContext))
        }
        thumbs = arr
        render()
    }

    private struct RenderParams {
        let preset: Int
        let frame: Int
        let aspect: EditorAspect
        let exposure: Double
        let contrast: Double
        let stampEnabled: Bool
        let stampText: String
        let location: String
        let focalMM: Double
        let zoom: CGFloat
    }

    private func currentParams() -> RenderParams {
        RenderParams(
            preset: presetIndex,
            frame: frameIndex,
            aspect: aspect,
            exposure: exposure,
            contrast: contrast,
            stampEnabled: stampEnabled,
            stampText: stampText,
            location: location,
            focalMM: focalMM,
            zoom: zoomFactor
        )
    }

    private func render() {
        guard let base = baseImage else { return }
        renderToken += 1
        let token = renderToken
        let p = currentParams()
        DispatchQueue.global(qos: .userInitiated).async {
            let out = EditorView.pipeline(base, params: p, maxSide: 1400)
            DispatchQueue.main.async {
                if token == renderToken {
                    preview = out
                }
            }
        }
    }

    private func renderFinal() -> UIImage {
        let src = originalFull ?? image
        return EditorView.pipeline(EditorView.normalized(src), params: currentParams(), maxSide: 2400)
    }

    private func save() {
        let out = renderFinal()
        UIImageWriteToSavedPhotosAlbum(out, nil, nil, nil)
        onSaved(out)
        withAnimation(.easeInOut(duration: 0.2)) { showSaved = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            dismiss()
        }
    }

    private func share() {
        let item: UIImage
        if shareOriginal {
            item = originalFull ?? image
        } else {
            item = renderFinal()
        }
        shareItems = [item]
        showShare = true
    }

    private static func resized(_ img: UIImage, maxSide: CGFloat) -> UIImage {
        let w = img.size.width
        let h = img.size.height
        let m = max(w, h)
        if m <= maxSide || m <= 0 { return img }
        let s = maxSide / m
        let size = CGSize(width: w * s, height: h * s)
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in
            img.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private static func normalized(_ img: UIImage) -> UIImage {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        let size = img.size
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in
            img.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private static func cropped(_ img: UIImage, to ratio: CGFloat) -> UIImage {
        let size = img.size
        guard size.width > 0, size.height > 0 else { return img }
        let current = size.width / size.height
        if abs(current - ratio) < 0.01 { return img }
        var cropRect = CGRect(origin: .zero, size: size)
        if current > ratio {
            let w = size.height * ratio
            cropRect = CGRect(x: (size.width - w) / 2, y: 0, width: w, height: size.height)
        } else {
            let h = size.width / ratio
            cropRect = CGRect(x: 0, y: (size.height - h) / 2, width: size.width, height: h)
        }
        guard let cg = img.cgImage else { return img }
        let sx = CGFloat(cg.width) / size.width
        let sy = CGFloat(cg.height) / size.height
        let pixelRect = CGRect(x: cropRect.origin.x * sx, y: cropRect.origin.y * sy, width: cropRect.width * sx, height: cropRect.height * sy)
        guard let croppedCG = cg.cropping(to: pixelRect) else { return img }
        return UIImage(cgImage: croppedCG)
    }

    private static func applyPreset(_ img: UIImage, _ index: Int, ciContext: CIContext) -> UIImage {
        guard index > 0, let ci = CIImage(image: img) else { return img }
        var out = ci
        switch index {
        case 1:
            // Warm
            let t = CIFilter.temperatureAndTint()
            t.inputImage = ci
            t.neutral = CIVector(x: 6500, y: 0)
            t.targetNeutral = CIVector(x: 4800, y: 8)
            if let o = t.outputImage { out = o }
            let c = CIFilter.colorControls()
            c.inputImage = out
            c.saturation = 1.08
            if let o = c.outputImage { out = o }
        case 2:
            // B&W
            let n = CIFilter.photoEffectNoir()
            n.inputImage = ci
            if let o = n.outputImage { out = o }
        default:
            break
        }
        guard let cg = ciContext.createCGImage(out, from: ci.extent) else { return img }
        return UIImage(cgImage: cg)
    }

    private static func applyAdjustments(_ ci: CIImage, exposure: Double, contrast: Double) -> CIImage {
        if abs(exposure) < 0.001 && abs(contrast - 1) < 0.001 { return ci }
        let c = CIFilter.colorControls()
        c.inputImage = ci
        c.brightness = Float(exposure * 0.4)
        c.contrast = Float(contrast)
        c.saturation = 1
        return c.outputImage ?? ci
    }

    private static func pipeline(_ source: UIImage, params: RenderParams, maxSide: CGFloat) -> UIImage {
        // Crop to the selected aspect, then filter and adjust.
        var img = cropped(source, to: params.aspect.ratio)
        img = resized(img, maxSide: maxSide)
        img = normalized(img)

        if let ci = CIImage(image: img) {
            var out = ci
            switch params.preset {
            case 1:
                let t = CIFilter.temperatureAndTint()
                t.inputImage = out
                t.neutral = CIVector(x: 6500, y: 0)
                t.targetNeutral = CIVector(x: 4800, y: 8)
                if let o = t.outputImage { out = o }
                let s = CIFilter.colorControls()
                s.inputImage = out
                s.saturation = 1.08
                if let o = s.outputImage { out = o }
            case 2:
                let n = CIFilter.photoEffectNoir()
                n.inputImage = out
                if let o = n.outputImage { out = o }
            default:
                break
            }
            out = applyAdjustments(out, exposure: params.exposure, contrast: params.contrast)
            if let cg = ciContext.createCGImage(out, from: ci.extent) {
                img = UIImage(cgImage: cg)
            }
        }

        return applyFrame(img, params: params)
    }

    private static func applyFrame(_ img: UIImage, params: RenderParams) -> UIImage {
        guard params.frame > 0 else { return img }
        let w = img.size.width
        let h = img.size.height
        let pad = w * 0.05
        let topPad = pad
        let isPolaroid = params.frame == 3
        let showStamp = params.stampEnabled
        let bottomPad: CGFloat
        if isPolaroid {
            bottomPad = showStamp ? pad * 3.6 : pad * 1.6
        } else {
            bottomPad = showStamp ? pad * 2.8 : pad
        }
        let canvas = CGSize(width: w + pad * 2, height: h + topPad + bottomPad)
        let bgColor: UIColor
        switch params.frame {
        case 1: bgColor = .white
        case 2: bgColor = UIColor(white: 0.045, alpha: 1)
        case 3: bgColor = UIColor(red: 0.96, green: 0.94, blue: 0.88, alpha: 1)
        default: bgColor = .white
        }

        let primary = params.stampText.trimmingCharacters(in: .whitespacesAndNewlines)
        let loc = params.location.trimmingCharacters(in: .whitespacesAndNewlines)
        var parts: [String] = []
        if !loc.isEmpty { parts.append(loc) }
        parts.append(String(format: "%.0fmm", params.focalMM))
        parts.append(String(format: "%.1fx", params.zoom))
        let secondary = parts.joined(separator: "  \u{2022}  ")

        let primaryColor: UIColor = params.frame == 2 ? .white : UIColor(white: 0.12, alpha: 1)
        let secondaryColor: UIColor = params.frame == 2 ? UIColor(white: 0.7, alpha: 1) : UIColor(white: 0.38, alpha: 1)

        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        return UIGraphicsImageRenderer(size: canvas, format: f).image { ctx in
            bgColor.setFill()
            ctx.fill(CGRect(origin: .zero, size: canvas))
            img.draw(in: CGRect(x: pad, y: topPad, width: w, height: h))

            guard showStamp else { return }

            let primaryFont = UIFont.systemFont(ofSize: pad * 0.62, weight: .bold)
            let secondaryFont = UIFont.systemFont(ofSize: pad * 0.42, weight: .medium)
            let pAttrs: [NSAttributedString.Key: Any] = [
                .font: primaryFont,
                .foregroundColor: primaryColor,
                .kern: 1.2
            ]
            let sAttrs: [NSAttributedString.Key: Any] = [
                .font: secondaryFont,
                .foregroundColor: secondaryColor,
                .kern: 0.8
            ]
            let pStr = NSAttributedString(string: primary, attributes: pAttrs)
            let sStr = NSAttributedString(string: secondary, attributes: sAttrs)
            let pSize = primary.isEmpty ? .zero : pStr.size()
            let sSize = secondary.isEmpty ? .zero : sStr.size()
            let gap: CGFloat = (pSize.height > 0 && sSize.height > 0) ? pad * 0.28 : 0
            let total = pSize.height + gap + sSize.height
            var y = h + topPad + (bottomPad - total) / 2
            if pSize.height > 0 {
                let x = (canvas.width - pSize.width) / 2
                pStr.draw(in: CGRect(x: x, y: y, width: pSize.width, height: pSize.height))
                y += pSize.height + gap
            }
            if sSize.height > 0 {
                let x = (canvas.width - sSize.width) / 2
                sStr.draw(in: CGRect(x: x, y: y, width: sSize.width, height: sSize.height))
            }
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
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
                .frame(width: 17, height: (index == 2 || index == 3) ? 15 : 17)
                .offset(y: (index == 2 || index == 3) ? -2 : 0)
            if index == 3 {
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color(white: 0.45))
                    .frame(width: 10, height: 2)
                    .offset(y: 9)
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
        case 1: return .white
        case 2: return Color(white: 0.05)
        default: return Color(red: 0.96, green: 0.94, blue: 0.88)
        }
    }
}
