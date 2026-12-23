package com.dimitrisky.scooter_key

import android.annotation.SuppressLint
import android.bluetooth.BluetoothManager
import android.bluetooth.le.BluetoothLeScanner
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.os.ParcelUuid
import io.flutter.plugin.common.EventChannel

/** Android suspends unfiltered BLE scans with the display off. Match the
 * MiBeacon product in service data, then let Dart verify the paired ID/MAC.
 * Permission checks take place in Radio before subscribing, without prompts. */
@SuppressLint("MissingPermission")
internal class BackgroundScan(context: Context) : EventChannel.StreamHandler {
    private val manager = context.getSystemService(BluetoothManager::class.java)
    private val beacon = ParcelUuid.fromString("0000fe95-0000-1000-8000-00805f9b34fb")
    private val filter = ScanFilter.Builder()
        .setServiceData(beacon, byteArrayOf(0, 0, 0x3d, 0x40), byteArrayOf(0, 0, -1, -1))
        .build()
    private val settings = ScanSettings.Builder()
        .setScanMode(ScanSettings.SCAN_MODE_BALANCED)
        .build()
    private var scanner: BluetoothLeScanner? = null
    private var callback: ScanCallback? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        stop()
        val listener = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, result: ScanResult) {
                if (callback !== this) return
                val data = result.scanRecord?.getServiceData(beacon) ?: return
                events.success(mapOf("id" to result.device.address, "rssi" to result.rssi, "data" to data))
            }

            override fun onScanFailed(errorCode: Int) {
                if (callback !== this) return
                stop()
                events.error("scan_failed", "Bluetooth discovery failed.", errorCode)
            }
        }
        try {
            val ble = manager?.adapter?.bluetoothLeScanner
            if (ble == null) {
                events.error("unavailable", "Bluetooth is unavailable.", null)
                return
            }
            scanner = ble
            callback = listener
            ble.startScan(listOf(filter), settings, listener)
        } catch (_: RuntimeException) {
            stop()
            events.error("scan_failed", "Could not start Bluetooth discovery.", null)
        }
    }

    override fun onCancel(arguments: Any?) = stop()

    fun stop() {
        val listener = callback ?: return
        callback = null
        val ble = scanner
        scanner = null
        try {
            ble?.stopScan(listener)
        } catch (_: RuntimeException) {
            // Bluetooth or its permission may have been switched off mid-scan.
        }
    }
}
