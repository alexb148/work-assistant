//
//  SystemActivityMonitor.swift
//  Work Assistant
//

import CoreAudio
import CoreMediaIO
import Foundation

/// Reads hardware-level "in use" flags for the microphone and camera.
/// This does not capture audio/video and does not require camera/microphone permission.
enum SystemActivityMonitor {

    static func isMicrophoneInUse() -> Bool {
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var deviceIDSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        var defaultInputAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let deviceStatus = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &defaultInputAddress, 0, nil, &deviceIDSize, &deviceID
        )
        guard deviceStatus == noErr, deviceID != kAudioObjectUnknown else { return false }

        var isRunning: UInt32 = 0
        var isRunningSize = UInt32(MemoryLayout<UInt32>.size)
        var runningAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let runningStatus = AudioObjectGetPropertyData(deviceID, &runningAddress, 0, nil, &isRunningSize, &isRunning)
        guard runningStatus == noErr else { return false }
        return isRunning != 0
    }

    static func isCameraInUse() -> Bool {
        var devicesAddress = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )

        var dataSize: UInt32 = 0
        var sizeStatus = CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &devicesAddress, 0, nil, &dataSize)
        guard sizeStatus == noErr, dataSize > 0 else { return false }

        let deviceCount = Int(dataSize) / MemoryLayout<CMIODeviceID>.size
        var devices = [CMIODeviceID](repeating: 0, count: deviceCount)
        var dataUsed: UInt32 = 0
        sizeStatus = CMIOObjectGetPropertyData(
            CMIOObjectID(kCMIOObjectSystemObject), &devicesAddress, 0, nil, dataSize, &dataUsed, &devices
        )
        guard sizeStatus == noErr else { return false }

        for device in devices {
            var isRunningSomewhere: UInt32 = 0
            var runningDataUsed: UInt32 = 0
            let runningSize = UInt32(MemoryLayout<UInt32>.size)
            var runningAddress = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
            )
            let status = CMIOObjectGetPropertyData(
                device, &runningAddress, 0, nil, runningSize, &runningDataUsed, &isRunningSomewhere
            )
            if status == noErr && isRunningSomewhere != 0 {
                return true
            }
        }
        return false
    }

    static func isCameraOrMicrophoneInUse() -> Bool {
        isMicrophoneInUse() || isCameraInUse()
    }
}
