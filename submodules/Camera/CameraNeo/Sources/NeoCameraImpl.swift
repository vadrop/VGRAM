import Foundation
import UIKit
import AVFoundation
import CoreMedia
import CoreVideo
import DeviceModel
import Camera

let roundVideoCaptureFrameRate: Double = 30.0

enum RoundVideoCaptureProfile: Int, CaseIterable {
    // Budget tiers: rear uses 16:9, front uses 4:3 to retain its field of view.
    case high
    case medium
    case vga

    init?(width: Int32, height: Int32, position: AVCaptureDevice.Position, frameRate: Double = 30.0) {
        switch (position, width, height) {
        case (.front, 1920, 1080) where frameRate > 30.0: self = .high
        case (.front, 1280, 720) where frameRate > 30.0: self = .medium
        case (.back, 1920, 1080), (.front, 1920, 1440): self = .high
        case (.back, 1280, 720), (.front, 1280, 960): self = .medium
        case (_, 640, 480): self = .vga
        default: return nil
        }
    }
}

private struct RoundVideoCaptureFormatCandidate {
    let profile: RoundVideoCaptureProfile?
    let isNV12: Bool
    let frameRateRanges: [ClosedRange<Double>]
    let supportsMultiCam: Bool
    let supportsStandardStabilization: Bool
    // MARK: VGram — vertical field of view in degrees; a round is cut from the short side, so this is how wide it looks.
    let verticalFieldOfView: Double
}

private func selectRoundVideoCaptureFormat(
    _ candidates: [RoundVideoCaptureFormatCandidate],
    requiresMultiCam: Bool,
    preferStabilization: Bool,
    preferMediumProfile: Bool,
    maximumProfile: RoundVideoCaptureProfile = .high,
    frameRate: Double = 30.0
) -> Int? {
    let eligible = candidates.indices.filter { index in
        let candidate = candidates[index]
        guard let profile = candidate.profile, profile.rawValue >= maximumProfile.rawValue else {
            return false
        }
        return candidate.isNV12
            && (!requiresMultiCam || candidate.supportsMultiCam)
            && candidate.frameRateRanges.contains(where: { $0.contains(frameRate) })
    }
    return eligible.min { lhsIndex, rhsIndex in
        let lhs = candidates[lhsIndex]
        let rhs = candidates[rhsIndex]
        // MARK: VGram — at 60 FPS take the widest picture first, so a 60 FPS round isn't zoomed in compared to 30 FPS.
        if frameRate > 30.0, abs(lhs.verticalFieldOfView - rhs.verticalFieldOfView) > 1.0 {
            return lhs.verticalFieldOfView > rhs.verticalFieldOfView
        }
        if preferStabilization, lhs.supportsStandardStabilization != rhs.supportsStandardStabilization {
            return lhs.supportsStandardStabilization
        }
        if lhs.profile != rhs.profile {
            if preferMediumProfile {
                if lhs.profile == .medium {
                    return true
                }
                if rhs.profile == .medium {
                    return false
                }
            }
            return lhs.profile!.rawValue < rhs.profile!.rawValue
        }
        let lhsMaximumFps = lhs.frameRateRanges.map(\.upperBound).max() ?? 0.0
        let rhsMaximumFps = rhs.frameRateRanges.map(\.upperBound).max() ?? 0.0
        if lhsMaximumFps != rhsMaximumFps {
            return lhsMaximumFps < rhsMaximumFps
        }
        return lhsIndex < rhsIndex
    }
}

func roundVideoCaptureCostsAreSupported(hardwareCost: Float, systemPressureCost: Float) -> Bool {
    return hardwareCost.isFinite && systemPressureCost.isFinite
        && hardwareCost <= 1.0 && systemPressureCost <= 1.0
}

func roundVideoCaptureFormat(
    for device: AVCaptureDevice,
    requiresMultiCam: Bool,
    mode: NeoCameraImpl.RoundVideoMode,
    maximumProfile: RoundVideoCaptureProfile = .high,
    frameRate: Double = 30.0,
    allowFrameRateFallback: Bool = true
) -> AVCaptureDevice.Format? {
    let formats = device.formats
    let candidates = formats.map { format -> RoundVideoCaptureFormatCandidate in
        let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        let subtype = CMFormatDescriptionGetMediaSubType(format.formatDescription)
        let supportsMultiCam: Bool
        if #available(iOS 13.0, *) {
            supportsMultiCam = format.isMultiCamSupported
        } else {
            supportsMultiCam = false
        }
        return RoundVideoCaptureFormatCandidate(
            profile: RoundVideoCaptureProfile(width: dimensions.width, height: dimensions.height, position: device.position, frameRate: frameRate),
            isNV12: subtype == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange || subtype == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            frameRateRanges: format.videoSupportedFrameRateRanges.map { $0.minFrameRate ... $0.maxFrameRate },
            supportsMultiCam: supportsMultiCam,
            supportsStandardStabilization: format.isVideoStabilizationModeSupported(.standard),
            verticalFieldOfView: roundVideoVerticalFieldOfView(format: format, width: dimensions.width, height: dimensions.height)
        )
    }
    guard let index = selectRoundVideoCaptureFormat(
        candidates,
        requiresMultiCam: requiresMultiCam,
        preferStabilization: mode != .vga && device.position == .back,
        preferMediumProfile: device.position == .front,
        maximumProfile: mode == .vga ? .vga : maximumProfile,
        frameRate: frameRate
    ) ?? (!allowFrameRateFallback ? nil : selectRoundVideoCaptureFormat(
        candidates,
        requiresMultiCam: requiresMultiCam,
        preferStabilization: mode != .vga && device.position == .back,
        preferMediumProfile: device.position == .front,
        maximumProfile: mode == .vga ? .vga : maximumProfile,
        frameRate: 30.0
    )) else {
        return nil
    }
    return formats[index]
}

private func roundVideoVerticalFieldOfView(format: AVCaptureDevice.Format, width: Int32, height: Int32) -> Double {
    let horizontal = Double(format.videoFieldOfView)
    guard horizontal.isFinite, horizontal > 0.0, width > 0, height > 0 else {
        return 0.0
    }
    let shortSide = Double(min(width, height))
    let longSide = Double(max(width, height))
    let halfAngle = horizontal * Double.pi / 360.0
    return atan(tan(halfAngle) * shortSide / longSide) * 360.0 / Double.pi
}

// MARK: VGram — whether both cameras can run together at 60 FPS (true MultiCam formats with 60 FPS on both sides).
private func supportsDualCameraCapture60(mode: NeoCameraImpl.RoundVideoMode) -> Bool {
    guard #available(iOS 13.0, *), AVCaptureMultiCamSession.isMultiCamSupported, !DeviceModel.current.isIpad, DeviceModel.current != .iPhoneXR else {
        return false
    }
    let positions: [AVCaptureDevice.Position] = [.back, .front]
    return positions.allSatisfy { position in
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) else {
            return false
        }
        return roundVideoCaptureFormat(for: device, requiresMultiCam: true, mode: mode, frameRate: 60.0, allowFrameRateFallback: false) != nil
    }
}

private func supportsDualCameraCapture(forRoundVideo: Bool, mode: NeoCameraImpl.RoundVideoMode) -> Bool {
    guard #available(iOS 13.0, *), AVCaptureMultiCamSession.isMultiCamSupported, !DeviceModel.current.isIpad else {
        return false
    }
    if forRoundVideo && DeviceModel.current == .iPhoneXR {
        return false
    }
    // MARK: VGram — 60 FPS rounds: most phones run two cameras together at 30 FPS at most. Two cameras stay on
    // (instant switch) when the phone can do 60 FPS in both, or when the user chose instant switching over 60 FPS.
    if forRoundVideo && ((UserDefaults.standard.object(forKey: "vadogram.roundVideo60FPS") as? Bool) ?? true) {
        if !supportsDualCameraCapture60(mode: mode) && !UserDefaults.standard.bool(forKey: "vadogram.roundInstantSwitch") {
            return false
        }
    }
    let positions: [AVCaptureDevice.Position] = [.back, .front]
    return positions.allSatisfy { position in
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) else {
            return false
        }
        return roundVideoCaptureFormat(for: device, requiresMultiCam: true, mode: mode) != nil
    }
}

public final class NeoCameraImpl: CameraImpl {
    public enum RoundVideoMode: String {
        case vga
        case hdBilinear
        case hdLanczos
    }

    public static let shared = NeoCameraImpl()

    private let roundVideoMode: RoundVideoMode
    private let log: ((String) -> Void)?

    public init(roundVideoMode: RoundVideoMode = .hdBilinear, log: ((String) -> Void)? = nil) {
        self.roundVideoMode = roundVideoMode
        self.log = log
        RoundVideoDecorationProvider.shared.warmUp()
    }

    public var isIpad: Bool {
        return DeviceModel.current.isIpad
    }

    public func isDualCameraSupported(forRoundVideo: Bool) -> Bool {
        return supportsDualCameraCapture(forRoundVideo: forRoundVideo, mode: self.roundVideoMode)
    }

    public func isDualCamera60Supported() -> Bool {
        return supportsDualCameraCapture60(mode: self.roundVideoMode)
    }

    public func makeCamera(
        configuration: Camera.Configuration,
        previewView: CameraSimplePreviewView?,
        secondaryPreviewView: CameraSimplePreviewView?
    ) -> CameraProtocol {
        let cameraPreviewView: CameraPreviewView?
        if let previewView {
            guard let previewView = previewView as? CameraPreviewView else {
                preconditionFailure()
            }
            cameraPreviewView = previewView
        } else {
            cameraPreviewView = nil
        }

        let cameraSecondaryPreviewView: CameraPreviewView?
        if let secondaryPreviewView {
            guard let secondaryPreviewView = secondaryPreviewView as? CameraPreviewView else {
                preconditionFailure()
            }
            cameraSecondaryPreviewView = secondaryPreviewView
        } else {
            cameraSecondaryPreviewView = nil
        }

        return CameraNeo(
            configuration: configuration,
            previewView: cameraPreviewView,
            secondaryPreviewView: cameraSecondaryPreviewView,
            useMultiCam: configuration.isDualEnabled && (!configuration.isRoundVideo || configuration.roundVideoProfile.frameRate <= 30.0 || self.isDualCamera60Supported()) && self.isDualCameraSupported(forRoundVideo: configuration.isRoundVideo),
            roundVideoMode: self.roundVideoMode,
            log: self.log
        )
    }

    public func makeCameraSimplePreviewView(frame: CGRect, main: Bool, roundVideo: Bool) -> CameraSimplePreviewView {
        return CameraPreviewView(frame: frame, main: main, roundVideo: roundVideo)
    }
}
