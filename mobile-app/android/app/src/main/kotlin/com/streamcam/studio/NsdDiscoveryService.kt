package com.streamcam.studio

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build

/**
 * Publica el servicio mDNS `_streamcam._tcp.` en la red Wi-Fi local para que
 * StreamCam Studio en Windows descubra este teléfono automáticamente.
 */
class NsdDiscoveryService(private val context: Context) {
    private var nsdManager: NsdManager? = null
    private var registrationListener: NsdManager.RegistrationListener? = null
    private var isRegistered = false

    fun register(port: Int) {
        if (isRegistered) return
        val manager = context.getSystemService(Context.NSD_SERVICE) as? NsdManager ?: return
        nsdManager = manager

        val serviceInfo = NsdServiceInfo().apply {
            serviceName = "StreamCam-${Build.MODEL.replace(" ", "-")}"
            serviceType = "_streamcam._tcp."
            setPort(port)
            setAttribute("model", "${Build.MANUFACTURER} ${Build.MODEL}")
            setAttribute("name", "${Build.MANUFACTURER} ${Build.MODEL}")
            setAttribute("platform", "android")
            setAttribute("api", Build.VERSION.SDK_INT.toString())
        }

        val listener = object : NsdManager.RegistrationListener {
            override fun onServiceRegistered(info: NsdServiceInfo) {
                isRegistered = true
            }

            override fun onRegistrationFailed(info: NsdServiceInfo, errorCode: Int) {
                isRegistered = false
            }

            override fun onServiceUnregistered(info: NsdServiceInfo) {
                isRegistered = false
            }

            override fun onUnregistrationFailed(info: NsdServiceInfo, errorCode: Int) {
                isRegistered = false
            }
        }

        registrationListener = listener
        runCatching {
            manager.registerService(serviceInfo, NsdManager.PROTOCOL_DNS_SD, listener)
        }
    }

    fun unregister() {
        val manager = nsdManager ?: return
        val listener = registrationListener ?: return
        if (isRegistered) {
            runCatching { manager.unregisterService(listener) }
        }
        isRegistered = false
    }
}
