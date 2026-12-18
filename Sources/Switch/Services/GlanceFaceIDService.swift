import Cocoa
import AVFoundation
import Vision
import CoreImage
import CryptoKit
import Security
import OpenDirectory
import LocalAuthentication
import Carbon.HIToolbox
import IOKit.pwr_mgt
import SwiftUI

public extension Notification.Name {
    static let glanceFaceIDStateDidChange = Notification.Name("SwitchGlanceFaceIDStateDidChange")
}

// MARK: - Configuration & Models

public enum GlanceSensitivity: String, CaseIterable, Identifiable, Sendable {
    case relaxed = "relaxed"
    case balanced = "balanced"
    case strict = "strict"
    
    public var id: String { rawValue }
    
    public var title: String {
        switch self {
        case .relaxed: return "Relaxed · Best for Low Light / Glasses"
        case .balanced: return "Balanced · Recommended"
        case .strict: return "Strict · High Precision"
        }
    }
    
    public var shortLabel: String {
        switch self {
        case .relaxed: return "Relaxed"
        case .balanced: return "Balanced"
        case .strict: return "Strict"
        }
    }
    
    public var threshold: Double {
        switch self {
        case .relaxed: return 0.58
        case .balanced: return 0.66
        case .strict: return 0.74
        }
    }
    
    public var maxFeatureDistance: Double {
        switch self {
        case .relaxed: return 0.55
        case .balanced: return 0.50
        case .strict: return 0.44
        }
    }
    
    public var maxGeometryRMS: Double {
        switch self {
        case .relaxed: return 0.22
        case .balanced: return 0.19
        case .strict: return 0.16
        }
    }
    
    public var minShadingZNCC: Double {
        switch self {
        case .relaxed: return 0.30
        case .balanced: return 0.38
        case .strict: return 0.45
        }
    }
}

public enum GlanceLivenessMode: String, CaseIterable, Identifiable, Sendable {
    case fast = "fast"
    case balanced = "balanced"
    case strict = "strict"
    
    public var id: String { rawValue }
    
    public var title: String {
        switch self {
        case .fast: return "Fast (~0.4s · Multi-Frame Match)"
        case .balanced: return "Balanced · Natural Motion Check"
        case .strict: return "Strict · Require Blink or Head Turn"
        }
    }
    
    public var shortLabel: String {
        switch self {
        case .fast: return "Fast"
        case .balanced: return "Balanced"
        case .strict: return "Strict Blink"
        }
    }
}

public enum GlanceTriggerMode: String, CaseIterable, Identifiable, Sendable {
    case smart = "smart"
    case wakeOnly = "wakeOnly"
    case instant = "instant"
    
    public var id: String { rawValue }
    
    public var title: String {
        switch self {
        case .smart: return "Smart Auto (Wake & Input Activity)"
        case .wakeOnly: return "Display Wake / Lid Open Only"
        case .instant: return "Immediate on Lock Screen"
        }
    }
}

public enum GlanceHUDState: Equatable, Sendable {
    case hidden
    case scanning(status: String, progress: Double)
    case liveness(hint: String)
    case matched(confidence: Int)
    case failed(reason: String)
}

public struct GlanceFaceTemplate: Codable, Sendable, Identifiable {
    public let id: UUID
    public let label: String
    public let capturedAt: Date
    public let featurePrint: [Float]
    public let geometry: [Float]
    public let shadingMap: [Float]
    public let yaw: Double
    public let roll: Double
}

public struct GlanceMatchBreakdown: Sendable {
    public let isMatch: Bool
    public let overallScore: Double
    public let featureScore: Double
    public let geometryScore: Double
    public let shadingScore: Double
    public let confidencePercent: Int
}

public struct GlanceFrameAnalysis: Sendable {
    public let boundingBox: CGRect
    public let yaw: Double
    public let pitch: Double
    public let roll: Double
    public let quality: Float
    public let leftEAR: Float
    public let rightEAR: Float
    public let noseRelativeX: Float
    public let lipVerticalGap: Float
    public let template: GlanceFaceTemplate
}

// MARK: - Encrypted Vault (Keychain + CryptoKit AES-GCM)

private final class GlanceVault: @unchecked Sendable {
    private let keyService = "com.armank.switch.glance.masterkey"
    private let keyAccount = "masterKey"
    private let passwordService = "com.armank.switch.glance.password"
    private let passwordAccount = NSUserName()
    
    private let lock = NSLock()
    private var cachedMasterKey: SymmetricKey?
    
    private var templatesFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        let dir = appSupport.appendingPathComponent("Switch", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("glance_face_templates.enc")
    }
    
    private func getOrCreateMasterKey() -> SymmetricKey? {
        lock.lock()
        defer { lock.unlock() }
        
        if let cached = cachedMasterKey {
            return cached
        }
        
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keyService,
            kSecAttrAccount as String: keyAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let keyData = result as? Data, keyData.count == 32 {
            let key = SymmetricKey(data: keyData)
            cachedMasterKey = key
            return key
        }
        
        // Create fresh 256-bit key
        let newKey = SymmetricKey(size: .bits256)
        let keyData = newKey.withUnsafeBytes { Data($0) }
        
        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keyService,
            kSecAttrAccount as String: keyAccount
        ]
        SecItemDelete(deleteQuery as CFDictionary)
        
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keyService,
            kSecAttrAccount as String: keyAccount,
            kSecValueData as String: keyData,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        if addStatus == errSecSuccess {
            cachedMasterKey = newKey
            return newKey
        }
        return nil
    }
    
    func savePassword(_ password: String) -> Bool {
        guard let key = getOrCreateMasterKey(),
              let plainData = password.data(using: .utf8),
              let sealed = try? AES.GCM.seal(plainData, using: key).combined else {
            return false
        }
        
        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: passwordService,
            kSecAttrAccount as String: passwordAccount
        ]
        SecItemDelete(deleteQuery as CFDictionary)
        
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: passwordService,
            kSecAttrAccount as String: passwordAccount,
            kSecValueData as String: sealed,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }
    
    func hasStoredPassword() -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: passwordService,
            kSecAttrAccount as String: passwordAccount,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        return SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess
    }
    
    func loadPassword() -> String? {
        guard let key = getOrCreateMasterKey() else { return nil }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: passwordService,
            kSecAttrAccount as String: passwordAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let combined = result as? Data,
              let box = try? AES.GCM.SealedBox(combined: combined),
              let plain = try? AES.GCM.open(box, using: key),
              let str = String(data: plain, encoding: .utf8) else {
            return nil
        }
        return str
    }
    
    func saveTemplates(_ templates: [GlanceFaceTemplate]) -> Bool {
        guard let key = getOrCreateMasterKey(),
              let encoded = try? JSONEncoder().encode(templates),
              let sealed = try? AES.GCM.seal(encoded, using: key).combined else {
            return false
        }
        do {
            try sealed.write(to: templatesFileURL, options: [.atomic])
            return true
        } catch {
            return false
        }
    }
    
    func loadTemplates() -> [GlanceFaceTemplate] {
        guard FileManager.default.fileExists(atPath: templatesFileURL.path),
              let key = getOrCreateMasterKey(),
              let data = try? Data(contentsOf: templatesFileURL),
              let box = try? AES.GCM.SealedBox(combined: data),
              let plain = try? AES.GCM.open(box, using: key),
              let decoded = try? JSONDecoder().decode([GlanceFaceTemplate].self, from: plain) else {
            return []
        }
        return decoded
    }
    
    func clearAll() {
        lock.lock()
        cachedMasterKey = nil
        lock.unlock()
        
        let deletePass: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: passwordService,
            kSecAttrAccount as String: passwordAccount
        ]
        SecItemDelete(deletePass as CFDictionary)
        
        let deleteKey: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keyService,
            kSecAttrAccount as String: keyAccount
        ]
        SecItemDelete(deleteKey as CFDictionary)
        
        try? FileManager.default.removeItem(at: templatesFileURL)
    }
    
    static func verifyMacOSLoginPassword(_ password: String) -> (valid: Bool, errorMessage: String?) {
        guard !password.isEmpty else {
            return (false, "Please enter your Mac login password.")
        }
        do {
            let session = ODSession.default()
            let node = try ODNode(session: session, type: ODNodeType(kODNodeTypeAuthentication))
            let record = try node.record(withRecordType: kODRecordTypeUsers, name: NSUserName(), attributes: nil)
            try record.verifyPassword(password)
            return (true, nil)
        } catch let error as NSError {
            if error.domain == "com.apple.OpenDirectory" && error.code == 5000 {
                return (false, "Incorrect password for user '\(NSUserName())'. Please try again.")
            }
            return (false, "Could not verify automatically (\(error.localizedDescription)).")
        }
    }
}

// MARK: - On-Device Vision Biometric Engine

private final class GlanceFaceEngine: @unchecked Sendable {
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private let grayColorSpace = CGColorSpaceCreateDeviceGray()
    
    func analyze(pixelBuffer: CVPixelBuffer, forEnrollment: Bool) -> GlanceFrameAnalysis? {
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        guard width > 0, height > 0 else { return nil }
        
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let imgSize = CGSize(width: width, height: height)
        
        let landmarksReq = VNDetectFaceLandmarksRequest()
        let qualityReq = VNDetectFaceCaptureQualityRequest()
        
        do {
            try VNImageRequestHandler(ciImage: ciImage, orientation: .up, options: [:])
                .perform([landmarksReq, qualityReq])
        } catch {
            return nil
        }
        
        guard let observations = landmarksReq.results, !observations.isEmpty else {
            return nil
        }
        
        // Pick largest primary face in frame
        guard let face = observations.max(by: {
            ($0.boundingBox.width * $0.boundingBox.height) < ($1.boundingBox.width * $1.boundingBox.height)
        }) else {
            return nil
        }
        
        let minBox: CGFloat = forEnrollment ? 0.16 : 0.12
        guard face.boundingBox.width >= minBox && face.boundingBox.height >= minBox else {
            return nil
        }
        
        let qualityObs = qualityReq.results?.min(by: {
            hypot($0.boundingBox.midX - face.boundingBox.midX, $0.boundingBox.midY - face.boundingBox.midY) <
            hypot($1.boundingBox.midX - face.boundingBox.midX, $1.boundingBox.midY - face.boundingBox.midY)
        })
        let quality = qualityObs?.faceCaptureQuality ?? face.faceCaptureQuality ?? 0.45
        let minQuality: Float = forEnrollment ? 0.22 : 0.14
        guard quality >= minQuality else {
            return nil
        }
        
        let yaw = face.yaw?.doubleValue ?? 0.0
        let roll = face.roll?.doubleValue ?? 0.0
        let pitch = face.pitch?.doubleValue ?? 0.0
        
        let maxYaw = forEnrollment ? 0.48 : 0.55
        guard abs(yaw) <= maxYaw && abs(roll) <= 0.50 else {
            return nil
        }
        
        guard let landmarks = face.landmarks,
              let leftEyeRegion = landmarks.leftEye,
              let rightEyeRegion = landmarks.rightEye else {
            return nil
        }
        
        let leftEyePts = leftEyeRegion.pointsInImage(imageSize: imgSize)
        let rightEyePts = rightEyeRegion.pointsInImage(imageSize: imgSize)
        guard !leftEyePts.isEmpty && !rightEyePts.isEmpty else { return nil }
        
        let leftCenter: CGPoint
        if let pupil = landmarks.leftPupil?.pointsInImage(imageSize: imgSize).first {
            leftCenter = pupil
        } else {
            leftCenter = centroid(leftEyePts)
        }
        
        let rightCenter: CGPoint
        if let pupil = landmarks.rightPupil?.pointsInImage(imageSize: imgSize).first {
            rightCenter = pupil
        } else {
            rightCenter = centroid(rightEyePts)
        }
        
        // Strictly order viewer-left vs viewer-right eye centers
        let e1 = leftCenter.x <= rightCenter.x ? leftCenter : rightCenter
        let e2 = leftCenter.x <= rightCenter.x ? rightCenter : leftCenter
        
        let dx = e2.x - e1.x
        let dy = e2.y - e1.y
        let ipd = hypot(dx, dy)
        guard ipd >= 24.0 else { return nil }
        
        let eyeRoll = atan2(dy, dx)
        let midpoint = CGPoint(x: (e1.x + e2.x) * 0.5, y: (e1.y + e2.y) * 0.5)
        
        // 1. Canonical 224x224 Eye-Aligned Interior Face Crop
        let targetIPD: CGFloat = 92.0
        let scale = targetIPD / ipd
        var alignTransform = CGAffineTransform.identity
        alignTransform = alignTransform.translatedBy(x: 112.0, y: 148.0)
        alignTransform = alignTransform.scaledBy(x: scale, y: scale)
        alignTransform = alignTransform.rotated(by: -eyeRoll)
        alignTransform = alignTransform.translatedBy(x: -midpoint.x, y: -midpoint.y)
        
        let alignedFace = ciImage
            .transformed(by: alignTransform)
            .cropped(to: CGRect(x: 0, y: 0, width: 224, height: 224))
        
        // 2. Neural FeaturePrint Embedding (Revision 2, 768-D)
        let fpReq = VNGenerateImageFeaturePrintRequest()
        if VNGenerateImageFeaturePrintRequest.supportedRevisions.contains(2) {
            fpReq.revision = 2
        }
        do {
            try VNImageRequestHandler(ciImage: alignedFace, options: [:]).perform([fpReq])
        } catch {
            return nil
        }
        guard let fpObs = fpReq.results?.first else { return nil }
        var featureVec = [Float](repeating: 0, count: fpObs.elementCount)
        _ = featureVec.withUnsafeMutableBytes { buf in
            fpObs.data.copyBytes(to: buf)
        }
        featureVec = l2Normalize(featureVec)
        guard !featureVec.isEmpty else { return nil }
        
        // 3. Illumination-Invariant 24x24 Oval-Masked Shading Map
        let shadingVec = computeShadingDescriptor(from: alignedFace)
        guard !shadingVec.isEmpty else { return nil }
        
        // 4. Scale- & Roll-Invariant Craniofacial Geometry Vector
        let geoVec = computeGeometryDescriptor(
            landmarks: landmarks,
            imageSize: imgSize,
            midpoint: midpoint,
            ipd: ipd,
            eyeRoll: eyeRoll
        )
        
        // 5. Liveness Eye Aspect Ratios & Non-Rigid Micro-Motion Metrics
        let lEAR = computeEyeAspectRatio(leftEyePts)
        let rEAR = computeEyeAspectRatio(rightEyePts)
        
        var noseRelX: Float = 0
        if let nosePts = landmarks.nose?.pointsInImage(imageSize: imgSize), let tip = nosePts.last {
            noseRelX = Float((tip.x - midpoint.x) / ipd)
        }
        
        var lipGap: Float = 0
        if let innerPts = landmarks.innerLips?.pointsInImage(imageSize: imgSize), !innerPts.isEmpty {
            let ys = innerPts.map { $0.y }
            lipGap = Float(((ys.max() ?? 0) - (ys.min() ?? 0)) / ipd)
        }
        
        let label = abs(yaw) > 0.16 ? (yaw > 0 ? "Right Angle" : "Left Angle") : "Front Look"
        let template = GlanceFaceTemplate(
            id: UUID(),
            label: label,
            capturedAt: Date(),
            featurePrint: featureVec,
            geometry: geoVec,
            shadingMap: shadingVec,
            yaw: yaw,
            roll: roll
        )
        
        return GlanceFrameAnalysis(
            boundingBox: face.boundingBox,
            yaw: yaw,
            pitch: pitch,
            roll: roll,
            quality: quality,
            leftEAR: lEAR,
            rightEAR: rEAR,
            noseRelativeX: noseRelX,
            lipVerticalGap: lipGap,
            template: template
        )
    }
    
    func compare(
        candidate: GlanceFaceTemplate,
        against enrolled: [GlanceFaceTemplate],
        sensitivity: GlanceSensitivity
    ) -> GlanceMatchBreakdown {
        guard !enrolled.isEmpty else {
            return GlanceMatchBreakdown(
                isMatch: false,
                overallScore: 0,
                featureScore: 0,
                geometryScore: 0,
                shadingScore: 0,
                confidencePercent: 0
            )
        }
        
        var scores: [(overall: Double, f: Double, g: Double, s: Double, dist: Double, rms: Double, zncc: Double)] = []
        
        for ref in enrolled {
            guard candidate.featurePrint.count == ref.featurePrint.count else { continue }
            
            let fpDist = Double(euclideanDistance(candidate.featurePrint, ref.featurePrint))
            let featureScore = exp(-pow(fpDist / 0.42, 2.0))
            
            let geoRms: Double
            let geometryScore: Double
            if !candidate.geometry.isEmpty && candidate.geometry.count == ref.geometry.count {
                geoRms = Double(rmsDistance(candidate.geometry, ref.geometry))
                geometryScore = exp(-pow(geoRms / 0.145, 2.0))
            } else {
                geoRms = 0.12
                geometryScore = 0.55
            }
            
            let zncc: Double
            let shadingScore: Double
            if !candidate.shadingMap.isEmpty && candidate.shadingMap.count == ref.shadingMap.count {
                zncc = Double(dotProduct(candidate.shadingMap, ref.shadingMap))
                shadingScore = max(0.0, min(1.0, (zncc - 0.15) / 0.72))
            } else {
                zncc = 0.5
                shadingScore = 0.5
            }
            
            let passesFloors = fpDist <= sensitivity.maxFeatureDistance
                && geoRms <= sensitivity.maxGeometryRMS
                && zncc >= sensitivity.minShadingZNCC
            
            var overall = (0.46 * featureScore) + (0.28 * geometryScore) + (0.26 * shadingScore)
            if !passesFloors {
                overall = min(overall, sensitivity.threshold - 0.06)
            }
            scores.append((overall, featureScore, geometryScore, shadingScore, fpDist, geoRms, zncc))
        }
        
        scores.sort { $0.overall > $1.overall }
        guard let best = scores.first else {
            return GlanceMatchBreakdown(
                isMatch: false,
                overallScore: 0,
                featureScore: 0,
                geometryScore: 0,
                shadingScore: 0,
                confidencePercent: 0
            )
        }
        
        let finalOverall: Double
        if scores.count >= 2 {
            finalOverall = 0.72 * best.overall + 0.28 * scores[1].overall
        } else {
            finalOverall = best.overall
        }
        
        let pct = Int(max(0, min(99, round(finalOverall * 100))))
        let matched = finalOverall >= sensitivity.threshold
            && best.dist <= sensitivity.maxFeatureDistance
            && best.rms <= sensitivity.maxGeometryRMS
            && best.zncc >= sensitivity.minShadingZNCC
        
        return GlanceMatchBreakdown(
            isMatch: matched,
            overallScore: finalOverall,
            featureScore: best.f,
            geometryScore: best.g,
            shadingScore: best.s,
            confidencePercent: pct
        )
    }
    
    // MARK: - Helpers
    
    private func computeShadingDescriptor(from alignedFace: CIImage) -> [Float] {
        let size = 24
        let scaleTransform = CGAffineTransform(scaleX: CGFloat(size) / 224.0, y: CGFloat(size) / 224.0)
        let small = alignedFace
            .transformed(by: scaleTransform)
            .cropped(to: CGRect(x: 0, y: 0, width: size, height: size))
        
        var pixels = [UInt8](repeating: 0, count: size * size)
        ciContext.render(
            small,
            toBitmap: &pixels,
            rowBytes: size,
            bounds: CGRect(x: 0, y: 0, width: size, height: size),
            format: .L8,
            colorSpace: grayColorSpace
        )
        
        // Oval mask over interior face (removes corners / neck edges)
        var masked = [Float](repeating: 0, count: size * size)
        var sum: Float = 0
        var activeCount: Float = 0
        
        for y in 0..<size {
            for x in 0..<size {
                let nx = (Float(x) - 11.5) / 10.2
                let ny = (Float(y) - 12.2) / 11.2
                if (nx * nx + ny * ny) <= 1.0 {
                    let val = Float(pixels[y * size + x]) / 255.0
                    masked[y * size + x] = val
                    sum += val
                    activeCount += 1.0
                }
            }
        }
        guard activeCount > 10 else { return [] }
        let mean = sum / activeCount
        
        var sqSum: Float = 0
        for y in 0..<size {
            for x in 0..<size {
                let nx = (Float(x) - 11.5) / 10.2
                let ny = (Float(y) - 12.2) / 11.2
                if (nx * nx + ny * ny) <= 1.0 {
                    let diff = masked[y * size + x] - mean
                    masked[y * size + x] = diff
                    sqSum += diff * diff
                }
            }
        }
        let norm = sqrt(sqSum)
        guard norm > 1e-5 else { return [] }
        return masked.map { $0 / norm }
    }
    
    private func computeGeometryDescriptor(
        landmarks: VNFaceLandmarks2D,
        imageSize: CGSize,
        midpoint: CGPoint,
        ipd: CGFloat,
        eyeRoll: CGFloat
    ) -> [Float] {
        let cosA = cos(-eyeRoll)
        let sinA = sin(-eyeRoll)
        
        func normalize(_ pts: [CGPoint]) -> [CGPoint] {
            pts.map { p in
                let dx = p.x - midpoint.x
                let dy = p.y - midpoint.y
                return CGPoint(
                    x: (dx * cosA - dy * sinA) / ipd,
                    y: (dx * sinA + dy * cosA) / ipd
                )
            }
        }
        
        let lEye = normalize(landmarks.leftEye?.pointsInImage(imageSize: imageSize) ?? [])
        let rEye = normalize(landmarks.rightEye?.pointsInImage(imageSize: imageSize) ?? [])
        let eyeA = (lEye.first?.x ?? 0) <= (rEye.first?.x ?? 0) ? lEye : rEye
        let eyeB = (lEye.first?.x ?? 0) <= (rEye.first?.x ?? 0) ? rEye : lEye
        
        let lBrow = normalize(landmarks.leftEyebrow?.pointsInImage(imageSize: imageSize) ?? [])
        let rBrow = normalize(landmarks.rightEyebrow?.pointsInImage(imageSize: imageSize) ?? [])
        let browA = (lBrow.first?.x ?? 0) <= (rBrow.first?.x ?? 0) ? lBrow : rBrow
        let browB = (lBrow.first?.x ?? 0) <= (rBrow.first?.x ?? 0) ? rBrow : lBrow
        
        let nose = normalize(landmarks.nose?.pointsInImage(imageSize: imageSize) ?? [])
        let crest = normalize(landmarks.noseCrest?.pointsInImage(imageSize: imageSize) ?? [])
        let lips = normalize(landmarks.outerLips?.pointsInImage(imageSize: imageSize) ?? [])
        let contour = normalize(landmarks.faceContour?.pointsInImage(imageSize: imageSize) ?? [])
        
        var features: [Float] = []
        
        // 1. Eye dimensions & inner spacing
        let eyeAW = widthOf(eyeA)
        let eyeBW = widthOf(eyeB)
        let eyeInnerGap = (eyeB.map { $0.x }.min() ?? 0.35) - (eyeA.map { $0.x }.max() ?? -0.35)
        features.append(contentsOf: [Float(eyeAW), Float(eyeBW), Float(eyeInnerGap)])
        
        // 2. Eyebrow heights & outer arches
        let browAMid = centroid(browA)
        let browBMid = centroid(browB)
        features.append(contentsOf: [
            Float(browAMid.y),
            Float(browBMid.y),
            Float(browA.map { $0.y }.max() ?? 0.25),
            Float(browB.map { $0.y }.max() ?? 0.25),
            Float(widthOf(browA)),
            Float(widthOf(browB))
        ])
        
        // 3. Nose structure (width, bridge length, tip depth)
        let noseW = widthOf(nose)
        let noseMinY = nose.map { $0.y }.min() ?? -0.60
        let crestTopY = crest.map { $0.y }.max() ?? 0.0
        features.append(contentsOf: [Float(noseW), Float(-noseMinY), Float(crestTopY - noseMinY)])
        
        // 4. Mouth structure (width, center depth, lip thickness)
        let mouthW = widthOf(lips)
        let mouthCenter = centroid(lips)
        let mouthH = heightOf(lips)
        let noseToMouth = noseMinY - mouthCenter.y
        features.append(contentsOf: [Float(mouthW), Float(-mouthCenter.y), Float(mouthH), Float(noseToMouth)])
        
        // 5. Jaw & cheek contour ratios
        let contourMinY = contour.map { $0.y }.min() ?? -1.55
        let cheekWidthUpper = bandWidth(contour, yCenter: -0.15, halfBand: 0.22)
        let cheekWidthMid = bandWidth(contour, yCenter: -0.60, halfBand: 0.22)
        let jawWidth = bandWidth(contour, yCenter: -1.05, halfBand: 0.25)
        let chinTaper = cheekWidthUpper > 0.1 ? (jawWidth / cheekWidthUpper) : 0.7
        features.append(contentsOf: [
            Float(-contourMinY),
            Float(cheekWidthUpper),
            Float(cheekWidthMid),
            Float(jawWidth),
            Float(chinTaper)
        ])
        
        // Symmetric pupil-to-mouth corner diagonals
        let leftCornerX = lips.map { $0.x }.min() ?? -0.35
        let rightCornerX = lips.map { $0.x }.max() ?? 0.35
        let dLeftCorner = hypot(leftCornerX + 0.5, mouthCenter.y)
        let dRightCorner = hypot(rightCornerX - 0.5, mouthCenter.y)
        features.append(contentsOf: [Float(dLeftCorner), Float(dRightCorner), Float(mouthW / max(0.2, noseW))])
        
        return features
    }
    
    private func computeEyeAspectRatio(_ pts: [CGPoint]) -> Float {
        guard pts.count >= 4 else { return 0.3 }
        let w = widthOf(pts)
        let h = heightOf(pts)
        guard w > 1 else { return 0.3 }
        return Float(h / w)
    }
    
    private func centroid(_ pts: [CGPoint]) -> CGPoint {
        guard !pts.isEmpty else { return .zero }
        var sx: CGFloat = 0
        var sy: CGFloat = 0
        for p in pts {
            sx += p.x
            sy += p.y
        }
        let n = CGFloat(pts.count)
        return CGPoint(x: sx / n, y: sy / n)
    }
    
    private func widthOf(_ pts: [CGPoint]) -> CGFloat {
        guard let minX = pts.map({ $0.x }).min(),
              let maxX = pts.map({ $0.x }).max() else { return 0 }
        return max(0, maxX - minX)
    }
    
    private func heightOf(_ pts: [CGPoint]) -> CGFloat {
        guard let minY = pts.map({ $0.y }).min(),
              let maxY = pts.map({ $0.y }).max() else { return 0 }
        return max(0, maxY - minY)
    }
    
    private func bandWidth(_ pts: [CGPoint], yCenter: CGFloat, halfBand: CGFloat) -> CGFloat {
        let filtered = pts.filter { abs($0.y - yCenter) <= halfBand }
        if filtered.count >= 2 {
            return widthOf(filtered)
        }
        return widthOf(pts) * 0.85
    }
    
    private func l2Normalize(_ vec: [Float]) -> [Float] {
        var sqSum: Float = 0
        for v in vec {
            sqSum += v * v
        }
        let norm = sqrt(sqSum)
        guard norm > 1e-6 else { return [] }
        return vec.map { $0 / norm }
    }
    
    private func dotProduct(_ a: [Float], _ b: [Float]) -> Float {
        let count = min(a.count, b.count)
        var sum: Float = 0
        for i in 0..<count {
            sum += a[i] * b[i]
        }
        return sum
    }
    
    private func euclideanDistance(_ a: [Float], _ b: [Float]) -> Float {
        let count = min(a.count, b.count)
        var sq: Float = 0
        for i in 0..<count {
            let d = a[i] - b[i]
            sq += d * d
        }
        return sqrt(sq)
    }
    
    private func rmsDistance(_ a: [Float], _ b: [Float]) -> Float {
        let count = min(a.count, b.count)
        guard count > 0 else { return 1.0 }
        var sq: Float = 0
        for i in 0..<count {
            let d = a[i] - b[i]
            sq += d * d
        }
        return sqrt(sq / Float(count))
    }
}

// MARK: - Keystroke Injector (Carbon Layout Mapping + Real CGEvent)

private final class GlanceKeystrokeInjector: @unchecked Sendable {
    private static func buildKeyMap() -> [Character: (CGKeyCode, Bool)] {
        var map: [Character: (CGKeyCode, Bool)] = [:]
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let layoutDataPtr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return map
        }
        let layoutData = unsafeBitCast(layoutDataPtr, to: CFData.self)
        guard let dataBytes = CFDataGetBytePtr(layoutData) else { return map }
        let keyboardLayout = UnsafeRawPointer(dataBytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        
        let excluded: Set<UInt16> = [36, 48, 51, 53] // Return, Tab, Delete, Esc
        let keyCodes = (Array(0...53) + [93, 94, 95]).filter { !excluded.contains($0) }
        let keyboardType = UInt32(LMGetKbdType())
        
        for (needsShift, modState) in [(false, UInt32(0)), (true, UInt32(shiftKey >> 8))] {
            for keyCode in keyCodes {
                var deadKeyState: UInt32 = 0
                var chars = [UniChar](repeating: 0, count: 4)
                var actualLength: Int = 0
                let status = UCKeyTranslate(
                    keyboardLayout,
                    keyCode,
                    UInt16(kUCKeyActionDown),
                    modState,
                    keyboardType,
                    OptionBits(kUCKeyTranslateNoDeadKeysBit),
                    &deadKeyState,
                    chars.count,
                    &actualLength,
                    &chars
                )
                if status == noErr && actualLength == 1,
                   let scalar = UnicodeScalar(chars[0]) {
                    let ch = Character(scalar)
                    if map[ch] == nil {
                        map[ch] = (CGKeyCode(keyCode), needsShift)
                    }
                }
            }
        }
        return map
    }
    
    static func wakeAndTypePassword(_ password: String) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        
        // Wake display & prevent sleep while typing
        var assertionID: IOPMAssertionID = 0
        IOPMAssertionDeclareUserActivity("Switch Face ID Unlock" as CFString, kIOPMUserActiveLocal, &assertionID)
        defer {
            if assertionID != 0 {
                IOPMAssertionRelease(assertionID)
            }
        }
        
        let keyMap = buildKeyMap()
        let src = CGEventSource(stateID: .hidSystemState)
        
        // Harmless modifier tap wakes the lock-screen password input field if display just woke
        if let wakeDown = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_Shift), keyDown: true),
           let wakeUp = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_Shift), keyDown: false) {
            wakeDown.post(tap: .cghidEventTap)
            usleep(6_000)
            wakeUp.post(tap: .cghidEventTap)
        }
        
        // Settle delay for lock screen password box focus
        usleep(200_000)
        
        // Clear any stray characters in the lock password box (Cmd+A, Backspace)
        if let aDown = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: true),
           let aUp = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: false),
           let bsDown = CGEvent(keyboardEventSource: src, virtualKey: 51, keyDown: true),
           let bsUp = CGEvent(keyboardEventSource: src, virtualKey: 51, keyDown: false) {
            aDown.flags = .maskCommand
            aUp.flags = .maskCommand
            aDown.post(tap: .cghidEventTap)
            usleep(6_000)
            aUp.post(tap: .cghidEventTap)
            usleep(15_000)
            bsDown.post(tap: .cghidEventTap)
            usleep(6_000)
            bsUp.post(tap: .cghidEventTap)
            usleep(25_000)
        }
        
        for ch in password {
            if let (keyCode, needsShift) = keyMap[ch] {
                if needsShift {
                    let shiftDown = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_Shift), keyDown: true)
                    shiftDown?.flags = .maskShift
                    shiftDown?.post(tap: .cghidEventTap)
                    usleep(4_000)
                }
                
                let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true)
                let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false)
                if needsShift {
                    down?.flags = .maskShift
                    up?.flags = .maskShift
                } else {
                    down?.flags = []
                    up?.flags = []
                }
                down?.post(tap: .cghidEventTap)
                usleep(5_000)
                up?.post(tap: .cghidEventTap)
                
                if needsShift {
                    usleep(4_000)
                    let shiftUp = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_Shift), keyDown: false)
                    shiftUp?.flags = []
                    shiftUp?.post(tap: .cghidEventTap)
                }
            } else {
                // Unicode fallback for non-ASCII characters
                let utf16 = Array(String(ch).utf16)
                if !utf16.isEmpty {
                    let down = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: true)
                    let up = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: false)
                    down?.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
                    up?.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
                    down?.post(tap: .cghidEventTap)
                    usleep(5_000)
                    up?.post(tap: .cghidEventTap)
                }
            }
            usleep(10_000)
        }
        
        usleep(40_000)
        if let retDown = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_Return), keyDown: true),
           let retUp = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_Return), keyDown: false) {
            retDown.post(tap: .cghidEventTap)
            usleep(8_000)
            retUp.post(tap: .cghidEventTap)
        }
        
        return true
    }
}

// MARK: - Dynamic Island / Notch Pill Panel

public final class GlanceNotchHUDPanel: NSPanel {
    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }
}

// MARK: - Glance Face ID Service Singleton

public final class GlanceFaceIDService: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    public static let shared = GlanceFaceIDService()
    
    // Published Service State
    @Published public private(set) var isEnabled: Bool = false
    @Published public private(set) var isEnrolled: Bool = false
    @Published public private(set) var hasPasswordSaved: Bool = false
    @Published public private(set) var isAccessibilityGranted: Bool = false
    @Published public private(set) var hasCameraPermission: Bool = true
    @Published public private(set) var enrolledTemplatesCount: Int = 0
    @Published public private(set) var isScreenLocked: Bool = false
    @Published public private(set) var isScanning: Bool = false
    @Published public private(set) var hudState: GlanceHUDState = .hidden
    
    // Enrollment & Setup State
    @Published public private(set) var isEnrolling: Bool = false
    @Published public private(set) var enrollmentProgress: Int = 0
    public let targetEnrollmentSamples: Int = 6
    @Published public private(set) var enrollmentGuidance: String = "Position your face in the circle"
    @Published public private(set) var liveFaceDetected: Bool = false
    @Published public private(set) var liveFaceQuality: Float = 0.0
    
    // Live Test & Diagnostics State
    @Published public private(set) var isLiveTesting: Bool = false
    @Published public private(set) var lastTestBreakdown: GlanceMatchBreakdown? = nil
    @Published public private(set) var lastTestLivenessPassed: Bool = false
    @Published public private(set) var lastTestStatus: String = ""
    @Published public private(set) var totalUnlocksCount: Int = 0
    
    // Settings
    @Published public var sensitivity: GlanceSensitivity = .balanced
    @Published public var livenessMode: GlanceLivenessMode = .balanced
    @Published public var triggerMode: GlanceTriggerMode = .smart
    @Published public var showNotchHUD: Bool = true
    @Published public var requireTouchIDToEnable: Bool = false
    
    // Internals
    private let vault = GlanceVault()
    private let engine = GlanceFaceEngine()
    private var templates: [GlanceFaceTemplate] = []
    
    private var captureSession: AVCaptureSession?
    private var videoOutput: AVCaptureVideoDataOutput?
    private let sessionQueue = DispatchQueue(label: "com.armank.switch.glance.session")
    private let visionQueue = DispatchQueue(label: "com.armank.switch.glance.vision")
    
    private var setupWindow: NSWindow?
    private var notchPanel: GlanceNotchHUDPanel?
    
    private var lastFrameProcessTime: TimeInterval = 0
    private var isProcessingFrame: Bool = false
    private var lastEnrollSampleTime: TimeInterval = 0
    private var lastEnrolledYaw: Double = -999
    private var enrollmentBuffer: [GlanceFaceTemplate] = []
    private var isAppendingAlternateLook: Bool = false
    
    // Recognition & Liveness Tracking
    private var matchedFrames: [GlanceFrameAnalysis] = []
    private var livenessStartTime: TimeInterval = 0
    private var scanStartTime: TimeInterval = 0
    private var lastLockTime: Date = .distantPast
    private var unlockCooldownUntil: Date = .distantPast
    private var consecutiveFailedUnlockAttempts: Int = 0
    private var isUnlockingNow: Bool = false
    
    private var watchdogTimer: Timer?
    private var permissionPollTimer: Timer?
    private var hudDismissWorkItem: DispatchWorkItem?
    private let bufferLock = NSLock()
    
    // Keys
    private let keyEnabled = "switch.glance.enabled"
    private let keySensitivity = "switch.glance.sensitivity"
    private let keyLiveness = "switch.glance.liveness"
    private let keyTrigger = "switch.glance.trigger"
    private let keyShowNotch = "switch.glance.showNotch"
    private let keyTouchIDGate = "switch.glance.touchIDGate"
    private let keyUnlockCount = "switch.glance.unlockCount"
    
    public var isFullyConfigured: Bool {
        isEnrolled && hasPasswordSaved
    }
    
    public var statusSubtitle: String {
        if !isEnrolled || !hasPasswordSaved {
            return "Needs Setup"
        }
        if !AXIsProcessTrusted() {
            return "Grant Accessibility"
        }
        if !isEnabled {
            return "Off"
        }
        if isScanning {
            return "Scanning..."
        }
        return "Ready · \(sensitivity.shortLabel)"
    }
    
    private override init() {
        super.init()
        loadConfiguration()
        setupSystemObservers()
        refreshPermissions()
    }
    
    // MARK: - Persistence & Configuration
    
    private func loadConfiguration() {
        self.templates = vault.loadTemplates()
        self.enrolledTemplatesCount = templates.count
        self.isEnrolled = !templates.isEmpty
        self.hasPasswordSaved = vault.hasStoredPassword()
        self.totalUnlocksCount = UserDefaults.standard.integer(forKey: keyUnlockCount)
        
        if let sRaw = UserDefaults.standard.string(forKey: keySensitivity),
           let s = GlanceSensitivity(rawValue: sRaw) {
            self.sensitivity = s
        }
        if let lRaw = UserDefaults.standard.string(forKey: keyLiveness),
           let l = GlanceLivenessMode(rawValue: lRaw) {
            self.livenessMode = l
        }
        if let tRaw = UserDefaults.standard.string(forKey: keyTrigger),
           let t = GlanceTriggerMode(rawValue: tRaw) {
            self.triggerMode = t
        }
        if UserDefaults.standard.object(forKey: keyShowNotch) != nil {
            self.showNotchHUD = UserDefaults.standard.bool(forKey: keyShowNotch)
        }
        self.requireTouchIDToEnable = UserDefaults.standard.bool(forKey: keyTouchIDGate)
        
        let wantEnabled = UserDefaults.standard.bool(forKey: keyEnabled)
        if wantEnabled && isFullyConfigured {
            self.isEnabled = true
            startWatchdogIfNeeded()
        } else {
            self.isEnabled = false
        }
    }
    
    public func refreshPermissions() {
        let ax = AXIsProcessTrusted()
        let camStatus = AVCaptureDevice.authorizationStatus(for: .video)
        DispatchQueue.main.async {
            self.isAccessibilityGranted = ax
            self.hasCameraPermission = (camStatus == .authorized)
        }
    }
    
    public func setSensitivity(_ s: GlanceSensitivity) {
        sensitivity = s
        UserDefaults.standard.set(s.rawValue, forKey: keySensitivity)
        NotificationCenter.default.post(name: .glanceFaceIDStateDidChange, object: isEnabled)
    }
    
    public func setLivenessMode(_ m: GlanceLivenessMode) {
        livenessMode = m
        UserDefaults.standard.set(m.rawValue, forKey: keyLiveness)
    }
    
    public func setTriggerMode(_ t: GlanceTriggerMode) {
        triggerMode = t
        UserDefaults.standard.set(t.rawValue, forKey: keyTrigger)
    }
    
    public func setShowNotchHUD(_ show: Bool) {
        showNotchHUD = show
        UserDefaults.standard.set(show, forKey: keyShowNotch)
    }
    
    public func setRequireTouchIDToEnable(_ required: Bool) {
        requireTouchIDToEnable = required
        UserDefaults.standard.set(required, forKey: keyTouchIDGate)
    }
    
    // MARK: - Enable / Toggle Controls
    
    public func toggle() {
        setEnabled(!isEnabled)
    }
    
    public func setEnabled(_ enable: Bool) {
        if enable {
            guard isFullyConfigured else {
                self.isEnabled = false
                DispatchQueue.main.async {
                    self.openSetupWindow()
                }
                NotificationCenter.default.post(name: .glanceFaceIDStateDidChange, object: false)
                return
            }
            
            if requireTouchIDToEnable && !isEnabled {
                authenticateOwner(reason: "Enable Glance Face ID Unlock") { [weak self] granted in
                    guard let self = self else { return }
                    if granted {
                        self.activateService()
                    } else {
                        self.isEnabled = false
                        NotificationCenter.default.post(name: .glanceFaceIDStateDidChange, object: false)
                    }
                }
                return
            }
            activateService()
        } else {
            deactivateService()
        }
    }
    
    private func activateService() {
        DispatchQueue.main.async {
            self.isEnabled = true
            UserDefaults.standard.set(true, forKey: self.keyEnabled)
            self.startWatchdogIfNeeded()
            NotificationCenter.default.post(name: .glanceFaceIDStateDidChange, object: true)
        }
    }
    
    private func deactivateService() {
        DispatchQueue.main.async {
            self.isEnabled = false
            UserDefaults.standard.set(false, forKey: self.keyEnabled)
            self.stopLockScreenScanning()
            self.stopWatchdog()
            NotificationCenter.default.post(name: .glanceFaceIDStateDidChange, object: false)
        }
    }
    
    private func authenticateOwner(reason: String, completion: @escaping (Bool) -> Void) {
        let context = LAContext()
        var err: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
            completion(true)
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, _ in
            DispatchQueue.main.async {
                completion(success)
            }
        }
    }
    
    // MARK: - Password & Reset Helpers
    
    public func verifyAndSavePassword(_ password: String, skipOSVerification: Bool = false) -> (success: Bool, message: String) {
        guard !password.isEmpty else {
            return (false, "Password cannot be empty.")
        }
        if !skipOSVerification {
            let check = GlanceVault.verifyMacOSLoginPassword(password)
            if !check.valid {
                return (false, check.errorMessage ?? "Invalid password.")
            }
        }
        let saved = vault.savePassword(password)
        DispatchQueue.main.async {
            self.hasPasswordSaved = saved
            NotificationCenter.default.post(name: .glanceFaceIDStateDidChange, object: self.isEnabled)
        }
        if saved {
            return (true, "Password verified and encrypted in Keychain.")
        } else {
            return (false, "Failed to save encrypted password to Keychain.")
        }
    }
    
    public func resetAllData() {
        deactivateService()
        stopCameraSessionIfNeeded()
        vault.clearAll()
        DispatchQueue.main.async {
            self.templates = []
            self.enrolledTemplatesCount = 0
            self.isEnrolled = false
            self.hasPasswordSaved = false
            self.enrollmentProgress = 0
            self.lastTestBreakdown = nil
            self.lastTestStatus = ""
            NotificationCenter.default.post(name: .glanceFaceIDStateDidChange, object: false)
        }
    }
    
    // MARK: - Enrollment Flow
    
    public func requestCameraAccess(completion: @escaping (Bool) -> Void) {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            DispatchQueue.main.async {
                self.hasCameraPermission = true
                completion(true)
            }
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    self.hasCameraPermission = granted
                    completion(granted)
                }
            }
        case .denied, .restricted:
            DispatchQueue.main.async {
                self.hasCameraPermission = false
                completion(false)
            }
        @unknown default:
            completion(false)
        }
    }
    
    public func requestAccessibilityPermission() {
        let options: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        refreshPermissions()
    }
    
    public func startEnrollment(appendAlternateLook: Bool = false) {
        requestCameraAccess { [weak self] granted in
            guard let self = self, granted else {
                self?.enrollmentGuidance = "Camera permission needed. Allow in System Settings."
                return
            }
            self.isLiveTesting = false
            self.isAppendingAlternateLook = appendAlternateLook
            self.bufferLock.lock()
            self.enrollmentBuffer = []
            self.lastEnrolledYaw = -999
            self.lastEnrollSampleTime = 0
            self.bufferLock.unlock()
            self.enrollmentProgress = 0
            self.isEnrolling = true
            self.enrollmentGuidance = appendAlternateLook
                ? "Look at camera with your alternate look / glasses..."
                : "Center your face in the circle..."
            self.startCameraSession()
        }
    }
    
    public func cancelEnrollment() {
        bufferLock.lock()
        isEnrolling = false
        enrollmentBuffer = []
        bufferLock.unlock()
        liveFaceDetected = false
        stopCameraSessionIfIdle()
    }
    
    public func startLiveTest() {
        guard isEnrolled else {
            openSetupWindow()
            return
        }
        requestCameraAccess { [weak self] granted in
            guard let self = self, granted else { return }
            self.isEnrolling = false
            self.isLiveTesting = true
            self.bufferLock.lock()
            self.matchedFrames = []
            self.bufferLock.unlock()
            self.livenessStartTime = ProcessInfo.processInfo.systemUptime
            self.scanStartTime = ProcessInfo.processInfo.systemUptime
            self.lastTestStatus = "Scanning your face..."
            self.lastTestLivenessPassed = false
            self.showNotchOverlay(state: .scanning(status: "Face ID Scanning...", progress: 0.2))
            self.startCameraSession()
        }
    }
    
    public func stopLiveTest() {
        isLiveTesting = false
        bufferLock.lock()
        matchedFrames = []
        bufferLock.unlock()
        liveFaceDetected = false
        stopCameraSessionIfIdle()
        scheduleDismissNotchHUD(delay: 1.8)
    }
    
    // MARK: - Camera Session Management
    
    public func getCaptureSession() -> AVCaptureSession? {
        return captureSession
    }
    
    private func startCameraSession() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            
            if self.captureSession == nil {
                let session = AVCaptureSession()
                session.sessionPreset = .medium // Fast 640x480 / 1280x720 low-latency pipeline
                
                guard let device = AVCaptureDevice.default(for: .video),
                      let input = try? AVCaptureDeviceInput(device: device) else {
                    DispatchQueue.main.async {
                        self.enrollmentGuidance = "No camera detected."
                    }
                    return
                }
                
                if session.canAddInput(input) {
                    session.addInput(input)
                }
                
                let output = AVCaptureVideoDataOutput()
                output.videoSettings = [
                    kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
                ]
                output.alwaysDiscardsLateVideoFrames = true
                output.setSampleBufferDelegate(self, queue: self.visionQueue)
                if session.canAddOutput(output) {
                    session.addOutput(output)
                }
                self.videoOutput = output
                self.captureSession = session
            }
            
            if let session = self.captureSession, !session.isRunning {
                session.startRunning()
            }
        }
    }
    
    private func stopCameraSessionIfIdle() {
        guard !isEnrolling && !isLiveTesting && !isScanning else { return }
        stopCameraSessionIfNeeded()
    }
    
    private func stopCameraSessionIfNeeded() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if let session = self.captureSession, session.isRunning {
                session.stopRunning()
            }
        }
    }
    
    // MARK: - AVCaptureVideoDataOutputSampleBufferDelegate
    
    public func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard isEnrolling || isLiveTesting || isScanning else { return }
        guard !isProcessingFrame else { return }
        
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastFrameProcessTime >= 0.14 else { return } // ~7 FPS
        lastFrameProcessTime = now
        
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        isProcessingFrame = true
        defer { isProcessingFrame = false }
        
        let forEnroll = isEnrolling
        let analysis = engine.analyze(pixelBuffer: pixelBuffer, forEnrollment: forEnroll)
        
        if let analysis = analysis {
            DispatchQueue.main.async {
                self.liveFaceDetected = true
                self.liveFaceQuality = analysis.quality
            }
            
            if forEnroll {
                processEnrollmentFrame(analysis, now: now)
            } else if isLiveTesting || isScanning {
                processRecognitionFrame(analysis, now: now, isTest: isLiveTesting)
            }
        } else {
            DispatchQueue.main.async {
                self.liveFaceDetected = false
                self.liveFaceQuality = 0
                if self.isEnrolling {
                    self.enrollmentGuidance = "Center your face cleanly in the circle"
                }
            }
            if !forEnroll && (isScanning || isLiveTesting) {
                checkScanTimeout(now: now)
            }
        }
    }
    
    // MARK: - Enrollment Sampling
    
    private func processEnrollmentFrame(_ analysis: GlanceFrameAnalysis, now: TimeInterval) {
        bufferLock.lock()
        guard isEnrolling else {
            bufferLock.unlock()
            return
        }
        guard now - lastEnrollSampleTime >= 0.42 else {
            bufferLock.unlock()
            return
        }
        
        // Encourage slight natural pose variation without blocking still users after 0.8s
        let yawDiff = abs(analysis.yaw - lastEnrolledYaw)
        if !enrollmentBuffer.isEmpty && yawDiff < 0.05 && (now - lastEnrollSampleTime) < 0.85 {
            bufferLock.unlock()
            DispatchQueue.main.async {
                self.enrollmentGuidance = "Great! Slightly turn your head or hold still..."
            }
            return
        }
        
        lastEnrollSampleTime = now
        lastEnrolledYaw = analysis.yaw
        enrollmentBuffer.append(analysis.template)
        let currentCount = enrollmentBuffer.count
        var finishedSamples: [GlanceFaceTemplate]? = nil
        if currentCount >= targetEnrollmentSamples {
            finishedSamples = enrollmentBuffer
            enrollmentBuffer = []
        }
        bufferLock.unlock()
        
        DispatchQueue.main.async {
            self.enrollmentProgress = currentCount
            NSSound(named: "Tink")?.play()
            
            if let samples = finishedSamples {
                self.finishEnrollment(with: samples)
            } else if currentCount < 2 {
                self.enrollmentGuidance = "Hold steady — capturing front face..."
            } else if currentCount < 4 {
                self.enrollmentGuidance = "Slowly turn slightly left or right..."
            } else {
                self.enrollmentGuidance = "Almost done — hold steady..."
            }
        }
    }
    
    private func finishEnrollment(with newSamples: [GlanceFaceTemplate]) {
        bufferLock.lock()
        isEnrolling = false
        enrollmentBuffer = []
        bufferLock.unlock()
        stopCameraSessionIfIdle()
        
        var finalList = isAppendingAlternateLook ? templates : []
        finalList.append(contentsOf: newSamples)
        if finalList.count > 18 {
            finalList = Array(finalList.suffix(18))
        }
        
        let saved = vault.saveTemplates(finalList)
        if saved {
            self.templates = finalList
            self.enrolledTemplatesCount = finalList.count
            self.isEnrolled = true
            self.enrollmentGuidance = "Face ID enrolled successfully!"
            NSSound(named: "Glass")?.play()
        } else {
            self.enrollmentGuidance = "Failed to encrypt and store face templates."
        }
        NotificationCenter.default.post(name: .glanceFaceIDStateDidChange, object: isEnabled)
    }
    
    // MARK: - Recognition & Liveness Pipeline
    
    private func processRecognitionFrame(_ analysis: GlanceFrameAnalysis, now: TimeInterval, isTest: Bool) {
        let breakdown = engine.compare(candidate: analysis.template, against: templates, sensitivity: sensitivity)
        
        DispatchQueue.main.async {
            if isTest {
                self.lastTestBreakdown = breakdown
            }
        }
        
        guard breakdown.isMatch else {
            bufferLock.lock()
            if matchedFrames.count > 0 && breakdown.overallScore < (sensitivity.threshold - 0.14) {
                matchedFrames.removeAll()
            }
            bufferLock.unlock()
            DispatchQueue.main.async {
                if isTest {
                    self.lastTestStatus = "Face detected (\(breakdown.confidencePercent)%) — below \(Int(self.sensitivity.threshold * 100))% threshold"
                }
            }
            checkScanTimeout(now: now)
            return
        }
        
        bufferLock.lock()
        matchedFrames.append(analysis)
        if matchedFrames.count > 12 {
            matchedFrames.removeFirst()
        }
        let snapshot = matchedFrames
        bufferLock.unlock()
        
        let livenessResult = evaluateLiveness(frames: snapshot)
        
        DispatchQueue.main.async {
            if livenessResult.passed {
                self.handleVerifiedMatch(confidence: breakdown.confidencePercent, isTest: isTest)
            } else {
                if isTest {
                    self.lastTestStatus = "Matched (\(breakdown.confidencePercent)%) · \(livenessResult.hint)"
                }
                self.showNotchOverlay(state: .liveness(hint: livenessResult.hint))
                self.checkScanTimeout(now: now)
            }
        }
    }
    
    private func evaluateLiveness(frames: [GlanceFrameAnalysis]) -> (passed: Bool, hint: String) {
        guard frames.count >= 2 else {
            return (false, "Verifying...")
        }
        
        let ears = frames.map { ($0.leftEAR + $0.rightEAR) * 0.5 }
        let minEAR = ears.min() ?? 0.3
        let maxEAR = ears.max() ?? 0.3
        let earDelta = maxEAR - minEAR
        
        let yaws = frames.map { $0.yaw }
        let pitches = frames.map { $0.pitch }
        let yawSpan = (yaws.max() ?? 0) - (yaws.min() ?? 0)
        let pitchSpan = (pitches.max() ?? 0) - (pitches.min() ?? 0)
        
        let lipGaps = frames.map { $0.lipVerticalGap }
        let lipDelta = (lipGaps.max() ?? 0) - (lipGaps.min() ?? 0)
        
        let noseXs = frames.map { $0.noseRelativeX }
        let noseDelta = (noseXs.max() ?? 0) - (noseXs.min() ?? 0)
        
        switch livenessMode {
        case .fast:
            if frames.count >= 3 {
                return (true, "Verified")
            }
            return (false, "Matching...")
            
        case .balanced:
            if frames.count >= 3 {
                let blinked = earDelta >= 0.045
                let movedNaturally = yawSpan >= 0.025 || pitchSpan >= 0.022 || noseDelta >= 0.015 || lipDelta >= 0.020
                if blinked || movedNaturally {
                    return (true, "Liveness Verified")
                }
            }
            return (false, "Blink or slightly move head...")
            
        case .strict:
            let blinked = earDelta >= 0.065 || (minEAR < 0.21 && maxEAR > 0.25)
            let clearTurn = yawSpan >= 0.075 || pitchSpan >= 0.065
            if blinked || clearTurn {
                return (true, "Liveness Verified")
            }
            return (false, "Please blink or nod slightly")
        }
    }
    
    private func checkScanTimeout(now: TimeInterval) {
        let elapsed = now - scanStartTime
        if elapsed >= 8.5 {
            DispatchQueue.main.async {
                if self.isLiveTesting {
                    self.lastTestStatus = "Timed out — Face not verified."
                    self.showNotchOverlay(state: .failed(reason: "Not Recognized"))
                    self.stopLiveTest()
                } else if self.isScanning {
                    // Save power: turn off webcam LED until next wake or HID activity
                    self.stopLockScreenScanning()
                }
            }
        }
    }
    
    private func handleVerifiedMatch(confidence: Int, isTest: Bool) {
        if isTest {
            lastTestLivenessPassed = true
            lastTestStatus = "Unlocked! (\(confidence)% Match · Liveness Verified)"
            NSSound(named: "Glass")?.play()
            showNotchOverlay(state: .matched(confidence: confidence))
            stopLiveTest()
            return
        }
        
        guard isScanning, !isUnlockingNow else { return }
        guard let password = vault.loadPassword(), !password.isEmpty else {
            stopLockScreenScanning()
            return
        }
        
        isUnlockingNow = true
        stopLockScreenScanning()
        showNotchOverlay(state: .matched(confidence: confidence))
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let ok = GlanceKeystrokeInjector.wakeAndTypePassword(password)
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                self.isUnlockingNow = false
                if !ok {
                    self.showNotchOverlay(state: .failed(reason: "Grant Accessibility"))
                    self.scheduleDismissNotchHUD(delay: 2.5)
                    return
                }
                
                if self.checkScreenLockedSession() {
                    // Password didn't unlock lock screen — back off cleanly to avoid OS lockout
                    self.consecutiveFailedUnlockAttempts += 1
                    self.unlockCooldownUntil = Date().addingTimeInterval(15.0)
                    self.showNotchOverlay(state: .failed(reason: "Check Saved Password"))
                    self.scheduleDismissNotchHUD(delay: 2.5)
                } else {
                    self.consecutiveFailedUnlockAttempts = 0
                    self.totalUnlocksCount += 1
                    UserDefaults.standard.set(self.totalUnlocksCount, forKey: self.keyUnlockCount)
                    self.scheduleDismissNotchHUD(delay: 1.6)
                }
            }
        }
    }
    
    // MARK: - Lock Screen Detection & Hardware Safety
    
    private func setupSystemObservers() {
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(onScreenLocked), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        dnc.addObserver(self, selector: #selector(onScreenUnlocked), name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)
        
        let wsnc = NSWorkspace.shared.notificationCenter
        wsnc.addObserver(self, selector: #selector(onDisplayDidWake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        wsnc.addObserver(self, selector: #selector(onDisplayDidWake), name: NSWorkspace.didWakeNotification, object: nil)
        wsnc.addObserver(self, selector: #selector(onDisplayWillSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        wsnc.addObserver(self, selector: #selector(onDisplayWillSleep), name: NSWorkspace.willSleepNotification, object: nil)
    }
    
    public func checkScreenLockedSession() -> Bool {
        if let dict = CGSessionCopyCurrentDictionary() as? [String: Any] {
            if let locked = dict["CGSSessionScreenIsLocked"] as? Bool {
                return locked
            }
            if let num = dict["CGSSessionScreenIsLocked"] as? NSNumber {
                return num.boolValue
            }
        }
        return false
    }
    
    private func isLidClosed() -> Bool {
        let rootDomain = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard rootDomain != 0 else { return false }
        defer { IOObjectRelease(rootDomain) }
        if let prop = IORegistryEntryCreateCFProperty(rootDomain, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0) {
            let val = prop.takeRetainedValue()
            if let b = val as? Bool { return b }
            if let n = val as? NSNumber { return n.boolValue }
        }
        return false
    }
    
    private func canActivateCameraNow() -> Bool {
        guard isEnabled, isFullyConfigured, !isUnlockingNow else { return false }
        guard Date() >= unlockCooldownUntil else { return false }
        guard consecutiveFailedUnlockAttempts < 2 else { return false }
        guard AXIsProcessTrusted() else { return false }
        guard CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { return false }
        // Prevent Dark Wake / backpack lid-closed camera activation
        if isLidClosed() && NSScreen.screens.count <= 1 {
            return false
        }
        return true
    }
    
    @objc private func onScreenLocked() {
        DispatchQueue.main.async {
            self.isScreenLocked = true
            self.lastLockTime = Date()
            self.bufferLock.lock()
            self.matchedFrames = []
            self.bufferLock.unlock()
            self.consecutiveFailedUnlockAttempts = 0
            
            if self.isEnabled && self.triggerMode == .instant && self.canActivateCameraNow() {
                self.beginLockScreenScanning()
            } else {
                // Ensure watchdog is running to catch wake / user activity after brief grace period
                self.startWatchdogIfNeeded()
            }
        }
    }
    
    @objc private func onScreenUnlocked() {
        DispatchQueue.main.async {
            self.isScreenLocked = false
            self.isUnlockingNow = false
            self.consecutiveFailedUnlockAttempts = 0
            self.stopLockScreenScanning()
        }
    }
    
    @objc private func onDisplayDidWake() {
        DispatchQueue.main.async {
            self.isScreenLocked = self.checkScreenLockedSession()
            guard self.isEnabled && self.isScreenLocked else { return }
            // Delay slightly for display & camera bus stabilization after wake
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                if self.isEnabled && self.checkScreenLockedSession() && self.canActivateCameraNow() {
                    self.beginLockScreenScanning()
                }
            }
        }
    }
    
    @objc private func onDisplayWillSleep() {
        DispatchQueue.main.async {
            self.stopLockScreenScanning()
        }
    }
    
    private func startWatchdogIfNeeded() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.watchdogTimer == nil else { return }
            let timer = Timer(timeInterval: 0.65, repeats: true) { [weak self] _ in
                self?.watchdogTick()
            }
            RunLoop.main.add(timer, forMode: .common)
            self.watchdogTimer = timer
        }
    }
    
    private func stopWatchdog() {
        DispatchQueue.main.async { [weak self] in
            self?.watchdogTimer?.invalidate()
            self?.watchdogTimer = nil
        }
    }
    
    private func watchdogTick() {
        guard isEnabled else { return }
        let locked = checkScreenLockedSession()
        if locked != isScreenLocked {
            isScreenLocked = locked
            if !locked {
                onScreenUnlocked()
                return
            } else {
                lastLockTime = Date()
            }
        }
        
        guard locked && !isScanning && canActivateCameraNow() else { return }
        
        let idleSeconds = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .null)
        let sinceLock = Date().timeIntervalSince(lastLockTime)
        
        switch triggerMode {
        case .instant:
            beginLockScreenScanning()
        case .smart:
            // Trigger on user presence (key/trackpad tap after lock) OR after 4.5s post-lock grace if user wakes clock
            if sinceLock >= 3.5 && idleSeconds <= 1.2 {
                beginLockScreenScanning()
            }
        case .wakeOnly:
            // Triggered exclusively via onDisplayDidWake above
            break
        }
    }
    
    private func beginLockScreenScanning() {
        guard !isScanning && canActivateCameraNow() else { return }
        isScanning = true
        bufferLock.lock()
        matchedFrames = []
        bufferLock.unlock()
        scanStartTime = ProcessInfo.processInfo.systemUptime
        showNotchOverlay(state: .scanning(status: "Face ID Scanning...", progress: 0.2))
        startCameraSession()
        NotificationCenter.default.post(name: .glanceFaceIDStateDidChange, object: isEnabled)
    }
    
    private func stopLockScreenScanning() {
        guard isScanning else { return }
        isScanning = false
        bufferLock.lock()
        matchedFrames = []
        bufferLock.unlock()
        liveFaceDetected = false
        stopCameraSessionIfIdle()
        NotificationCenter.default.post(name: .glanceFaceIDStateDidChange, object: isEnabled)
        
        if case .scanning = hudState {
            hudState = .hidden
            notchPanel?.orderOut(nil)
        } else if case .liveness = hudState {
            hudState = .hidden
            notchPanel?.orderOut(nil)
        }
    }
    
    // MARK: - Dynamic Island / Notch Pill Overlay
    
    public func showNotchOverlay(state: GlanceHUDState) {
        guard showNotchHUD || isLiveTesting else { return }
        hudDismissWorkItem?.cancel()
        self.hudState = state
        
        if state == .hidden {
            notchPanel?.orderOut(nil)
            return
        }
        
        if notchPanel == nil {
            let screen = NSScreen.main ?? NSScreen()
            let width: CGFloat = 290
            let height: CGFloat = 54
            let x = screen.frame.midX - width / 2
            let y = screen.frame.maxY - height - 6
            
            let panel = GlanceNotchHUDPanel(
                contentRect: NSRect(x: x, y: y, width: width, height: height),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary]
            panel.contentView = NSHostingView(rootView: GlanceNotchHUDView(service: self))
            notchPanel = panel
        } else if let panel = notchPanel, let screen = NSScreen.main {
            let x = screen.frame.midX - panel.frame.width / 2
            let y = screen.frame.maxY - panel.frame.height - 6
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }
        
        notchPanel?.orderFrontRegardless()
    }
    
    private func scheduleDismissNotchHUD(delay: TimeInterval) {
        hudDismissWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.hudState = .hidden
            self?.notchPanel?.orderOut(nil)
        }
        hudDismissWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }
    
    // MARK: - Setup Window Management
    
    public func openSetupWindow() {
        refreshPermissions()
        
        if let win = setupWindow {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            startPermissionPolling()
            return
        }
        
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 610),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.center()
        win.title = "Face ID Unlock (Glance) • Easy Setup"
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.isMovableByWindowBackground = true
        win.backgroundColor = .clear
        win.isReleasedWhenClosed = false
        win.contentView = NSHostingView(rootView: GlanceFaceIDSetupView(service: self, onClose: { [weak self] in
            self?.closeSetupWindow()
        }))
        
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: win,
            queue: .main
        ) { [weak self] _ in
            self?.cancelEnrollment()
            self?.stopLiveTest()
            self?.stopPermissionPolling()
        }
        
        setupWindow = win
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        startPermissionPolling()
    }
    
    public func closeSetupWindow() {
        cancelEnrollment()
        stopLiveTest()
        stopPermissionPolling()
        setupWindow?.close()
    }
    
    private func startPermissionPolling() {
        permissionPollTimer?.invalidate()
        permissionPollTimer = Timer.scheduledTimer(withTimeInterval: 0.9, repeats: true) { [weak self] _ in
            self?.refreshPermissions()
        }
    }
    
    private func stopPermissionPolling() {
        permissionPollTimer?.invalidate()
        permissionPollTimer = nil
    }
}
