package com.example.jsh_service_dashboard

import android.Manifest
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.os.Build
import android.util.Log
import androidx.core.app.ActivityCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.OutputStream
import java.util.UUID

/**
 * نسخه ۴ — فاز ۵: کانال پلتفرم پرینتر حرارتی (jsh.thermal_printer)
 * سه اتصال:
 *  - بلوتوث SPP (UUID کلاسیک پرینترها) — فهرست جفت‌شده‌ها + اتصال + نوشتن
 *  - USB-OTG — فهرست دستگاه‌های کلاس پرینتر/سریال + claim کردن endpoint خروجی
 *  - شبکه TCP:9100 — در سمت Dart با dart:io (بدون نیاز به این کانال)
 * دسترسی BLUETOOTH_CONNECT روی اندروید ۱۲+ در لحظه list/connect درخواست می‌شود.
 */
class MainActivity : FlutterActivity() {
    companion object {
        const val CHANNEL = "jsh.thermal_printer"
        // UUID در کاتلین ثابت زمان کامپایل نیست — val معمولی
        private val SPP_UUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
        const val BT_PERM_REQ = 4711
    }

    private var btSocket: BluetoothSocket? = null
    private var btOut: OutputStream? = null
    private var usbConnection: android.hardware.usb.UsbDeviceConnection? = null
    private var usbEndpoint: android.hardware.usb.UsbEndpoint? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "list" -> {
                            val kind = call.argument<String>("kind") ?: "bt"
                            if (kind == "bt") {
                                if (!ensureBtPermission()) {
                                    result.error("permission", "دسترسی بلوتوث داده نشد", null)
                                    return@setMethodCallHandler
                                }
                                result.success(listBluetooth())
                            } else {
                                result.success(listUsb())
                            }
                        }
                        "connect" -> {
                            val kind = call.argument<String>("kind") ?: "bt"
                            if (kind == "bt") {
                                if (!ensureBtPermission()) {
                                    result.error("permission", "دسترسی بلوتوث داده نشد", null)
                                    return@setMethodCallHandler
                                }
                                connectBt(call.argument<String>("address") ?: "")
                                result.success(true)
                            } else {
                                connectUsb(
                                    call.argument<Int>("vendorId") ?: -1,
                                    call.argument<Int>("productId") ?: -1
                                )
                                result.success(true)
                            }
                        }
                        "write" -> {
                            val kind = call.argument<String>("kind") ?: "bt"
                            val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                            if (kind == "bt") {
                                val out = btOut ?: run {
                                    connectBt(call.argument<String>("address") ?: "")
                                    btOut
                                } ?: throw IllegalStateException("اتصال بلوتوث برقرار نشد")
                                out.write(bytes)
                                out.flush()
                                result.success(true)
                            } else {
                                val conn = usbConnection ?: run {
                                    connectUsb(
                                        call.argument<Int>("vendorId") ?: -1,
                                        call.argument<Int>("productId") ?: -1
                                    )
                                    usbConnection
                                } ?: throw IllegalStateException("اتصال USB برقرار نشد")
                                val ep = usbEndpoint ?: throw IllegalStateException("پورت خروجی پرینتر یافت نشد")
                                var offset = 0
                                while (offset < bytes.size) {
                                    val chunk = minOf(16384, bytes.size - offset)
                                    val sent = conn.bulkTransfer(
                                        ep,
                                        bytes.copyOfRange(offset, offset + chunk),
                                        chunk,
                                        2000
                                    )
                                    if (sent < 0) throw IllegalStateException("نوشتن USB ناموفق بود")
                                    offset += chunk
                                }
                                result.success(true)
                            }
                        }
                        "disconnect" -> {
                            disconnectAll()
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: SecurityException) {
                    result.error("permission", e.message, null)
                } catch (e: Exception) {
                    result.error("error", e.message, null)
                }
            }
    }

    // ── بلوتوث ──
    private fun btAdapter(): BluetoothAdapter? {
        val mgr = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        return mgr?.adapter
    }

    private fun ensureBtPermission(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val ok = ActivityCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) ==
                PackageManager.PERMISSION_GRANTED
            if (!ok) {
                ActivityCompat.requestPermissions(
                    this,
                    arrayOf(Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_SCAN),
                    BT_PERM_REQ
                )
            }
            return ok
        }
        // اندروید ۱۱ و پایین‌تر — مجوز BLUETOOTH در مانیفست کافی است
        return ActivityCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun deviceName(d: BluetoothDevice): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            ActivityCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) ==
            PackageManager.PERMISSION_GRANTED
        ) d.name ?: d.address else d.address

    private fun listBluetooth(): List<Map<String, Any?>> {
        val adapter = btAdapter() ?: return emptyList()
        if (!adapter.isEnabled) return emptyList()
        val out = mutableListOf<Map<String, Any?>>()
        for (d in adapter.bondedDevices) {
            // همه دستگاه‌های جفت‌شده — پرینترها معمولاً نام مشخص دارند؛
            // کاربر خودش انتخاب می‌کند؛ کلاس پرینتر اولویت ندارد چون
            // برخی پرینترها کلاس متفاوت گزارش می‌کنند.
            out.add(
                mapOf(
                    "kind" to "bt",
                    "name" to deviceName(d),
                    "address" to d.address
                )
            )
        }
        return out
    }

    private fun connectBt(address: String) {
        val adapter = btAdapter() ?: throw IllegalStateException("بلوتوث این دستگاه موجود نیست")
        if (!adapter.isEnabled) throw IllegalStateException("بلوتوث خاموش است")
        val device = adapter.getRemoteDevice(address)
        try {
            btSocket?.close()
        } catch (_: Exception) {
        }
        val sock = device.createRfcommSocketToServiceRecord(SPP_UUID)
        try {
            adapter.cancelDiscovery()
            sock.connect()
            btSocket = sock
            btOut = sock.outputStream
        } catch (e: Exception) {
            try {
                sock.close()
            } catch (_: Exception) {
            }
            throw IllegalStateException("اتصال بلوتوث ناموفق: ${e.message}")
        }
    }

    // ── USB-OTG ──
    private fun usbManager(): UsbManager =
        getSystemService(Context.USB_SERVICE) as UsbManager

    private fun listUsb(): List<Map<String, Any?>> {
        val mgr = usbManager()
        val out = mutableListOf<Map<String, Any?>>()
        for (d in mgr.deviceList.values) {
            if (hasPrinterEndpoint(d)) {
                out.add(
                    mapOf(
                        "kind" to "usb",
                        "name" to (d.productName ?: "USB ${d.vendorId}:${d.productId}"),
                        "address" to "${d.vendorId}:${d.productId}",
                        "vendorId" to d.vendorId,
                        "productId" to d.productId
                    )
                )
            }
        }
        return out
    }

    private fun hasPrinterEndpoint(d: UsbDevice): Boolean {
        for (i in 0 until d.interfaceCount) {
            val intf = d.getInterface(i)
            // کلاس ۷ = پرینتر؛ برخی پرینترهای حرارتی کلاس vendor دارند —
            // هر اینترفیس با endpoint خروجی bulk قابل قبول است
            if (intf.interfaceClass == UsbConstants.USB_CLASS_PRINTER) return true
            for (j in 0 until intf.endpointCount) {
                if (intf.getEndpoint(j).type == UsbConstants.USB_ENDPOINT_XFER_BULK &&
                    intf.getEndpoint(j).direction == UsbConstants.USB_DIR_OUT
                ) return true
            }
        }
        return false
    }

    private fun connectUsb(vendorId: Int, productId: Int) {
        val mgr = usbManager()
        var target: UsbDevice? = null
        for (d in mgr.deviceList.values) {
            if (d.vendorId == vendorId && d.productId == productId) {
                target = d
                break
            }
        }
        if (target == null) throw IllegalStateException("پرینتر USB یافت نشد")
        var intf: android.hardware.usb.UsbInterface? = null
        var ep: android.hardware.usb.UsbEndpoint? = null
        for (i in 0 until target.interfaceCount) {
            val itf = target.getInterface(i)
            for (j in 0 until itf.endpointCount) {
                val e = itf.getEndpoint(j)
                if (e.type == UsbConstants.USB_ENDPOINT_XFER_BULK && e.direction == UsbConstants.USB_DIR_OUT) {
                    intf = itf
                    ep = e
                    break
                }
            }
            if (intf != null) break
        }
        if (intf == null || ep == null) throw IllegalStateException("پورت خروجی پرینتر یافت نشد")
        val conn = mgr.openDevice(target) ?: throw IllegalStateException("بازکردن دستگاه USB ناموفق بود")
        if (!conn.claimInterface(intf, true)) {
            conn.close()
            throw IllegalStateException("اشغال اینترفیس USB ناموفق بود")
        }
        usbConnection = conn
        usbEndpoint = ep
    }

    private fun disconnectAll() {
        try {
            btOut?.flush()
        } catch (_: Exception) {
        }
        try {
            btSocket?.close()
        } catch (_: Exception) {
        }
        btSocket = null
        btOut = null
        try {
            usbConnection?.close()
        } catch (_: Exception) {
        }
        usbConnection = null
        usbEndpoint = null
    }
}
