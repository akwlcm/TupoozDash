// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.ble

/**
 * Parsed Ninebot / Segway BLE manufacturer advertisement packet.
 * Exact 1:1 port of iOS `NinebotBLEAdvertisement.swift`.
 *
 * Supports all three manufacturer formats observed on Ninebot two-wheelers & scooters:
 * - On-air `0x4E42` ("NB") / Android SIG LE company ID `0x424E`
 * - On-air `0x4E43` ("NC") / Android SIG LE company ID `0x434E`
 * - On-air `0x1F0F` (TLV) / Android SIG LE company ID `0x0F1F`
 *
 * Both advertised protocol versions `v2` and `v3` support the local `0x5B -> 0x5C -> 0x5D`
 * handshake over NUS with physical owner P-button confirmation.
 */
data class NinebotBLEAdvertisement(
    val manufacturerIDOnAir: Int,
    val protocolVersion: Int,
    val modelCode: Int? = null,
    val advertisedSNBytes: ByteArray? = null,
    val rawTLVs: List<TLV> = emptyList(),
    val isPowerConnected: Boolean = false
) {
    data class TLV(val type: Int, val value: ByteArray) {
        override fun equals(other: Any?): Boolean {
            if (this === other) return true
            if (other !is TLV) return false
            return type == other.type && value.contentEquals(other.value)
        }

        override fun hashCode(): Int = 31 * type + value.contentHashCode()
    }

    val advertisedSNLength: Int?
        get() = advertisedSNBytes?.size

    val supportsLocalPairing: Boolean
        get() = supportsLocalPairing(protocolVersion)

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is NinebotBLEAdvertisement) return false
        return manufacturerIDOnAir == other.manufacturerIDOnAir &&
            protocolVersion == other.protocolVersion &&
            modelCode == other.modelCode &&
            (advertisedSNBytes?.contentEquals(other.advertisedSNBytes) ?: (other.advertisedSNBytes == null)) &&
            rawTLVs == other.rawTLVs &&
            isPowerConnected == other.isPowerConnected
    }

    override fun hashCode(): Int {
        var result = manufacturerIDOnAir
        result = 31 * result + protocolVersion
        result = 31 * result + (modelCode ?: 0)
        result = 31 * result + (advertisedSNBytes?.contentHashCode() ?: 0)
        result = 31 * result + rawTLVs.hashCode()
        result = 31 * result + isPowerConnected.hashCode()
        return result
    }

    companion object {
        fun supportsLocalPairing(version: Int): Boolean = version == 2 || version == 3

        fun isKnownOnAirManufacturerID(id: Int): Boolean {
            val v = id and 0xFFFF
            return v == 0x4E42 || v == 0x4E43 || v == 0x1F0F
        }

        fun isKnownLittleEndianCompanyID(id: Int): Boolean {
            val v = id and 0xFFFF
            return v == 0x424E || v == 0x434E || v == 0x0F1F
        }

        /** Parses raw CoreBluetooth-style manufacturer data starting with 2 on-air manufacturer bytes. */
        fun parseRawManufacturerData(raw: ByteArray): NinebotBLEAdvertisement? {
            if (raw.size < 4) return null
            val onAirID = ((raw[0].toInt() and 0xFF) shl 8) or (raw[1].toInt() and 0xFF)
            if (!isKnownOnAirManufacturerID(onAirID)) return null
            return parseBody(onAirID, raw.copyOfRange(2, raw.size))
        }

        /** Parses Android `ScanRecord.getManufacturerSpecificData(companyId)` payload (without 2-byte company ID). */
        fun parse(companyIDLittleEndian: Int, payloadWithChecksum: ByteArray): NinebotBLEAdvertisement? {
            val onAirID = when (companyIDLittleEndian and 0xFFFF) {
                0x424E -> 0x4E42
                0x434E -> 0x4E43
                0x0F1F -> 0x1F0F
                else -> return null
            }
            return parseBody(onAirID, payloadWithChecksum)
        }

        private fun parseBody(onAirID: Int, payloadWithChecksum: ByteArray): NinebotBLEAdvertisement? {
            if (payloadWithChecksum.size < 2) return null
            val payloadEnd = payloadWithChecksum.size - 1
            var sum = 0
            for (i in 0 until payloadEnd) {
                sum = (sum + (payloadWithChecksum[i].toInt() and 0xFF)) and 0xFF
            }
            val expectedChecksum = sum.inv() and 0xFF
            if (expectedChecksum != (payloadWithChecksum[payloadEnd].toInt() and 0xFF)) return null

            val payloadLen = payloadEnd
            var version = 0
            var model: Int? = null
            var serialBytes: ByteArray? = null
            val tlvs = ArrayList<TLV>()
            var powerConnected = false

            when (onAirID) {
                0x4E42 -> {
                    if (payloadLen < 2) return null
                    val kind = payloadWithChecksum[0].toInt() and 0xFF
                    version = payloadWithChecksum[1].toInt() and 0xFF
                    if (kind in 1..15) {
                        if (payloadLen < 4) return null
                        model = (kind shl 8) or (payloadWithChecksum[3].toInt() and 0xFF)
                    } else {
                        model = kind
                    }
                    if (kind == 51 && payloadLen >= 3) {
                        powerConnected = ((payloadWithChecksum[2].toInt() and 0xFF) and 0x04) != 0
                    }
                }

                0x4E43 -> {
                    if (payloadLen < 3) return null
                    model = ((payloadWithChecksum[0].toInt() and 0xFF) shl 8) or
                        (payloadWithChecksum[1].toInt() and 0xFF)
                    version = payloadWithChecksum[2].toInt() and 0xFF
                }

                0x1F0F -> {
                    if (payloadLen < 1) return null
                    version = (payloadWithChecksum[0].toInt() and 0xFF) and 0x0F
                    var pos = 1
                    while (pos < payloadLen) {
                        val marker = payloadWithChecksum[pos].toInt() and 0xFF
                        pos += 1
                        val tlvType = marker ushr 5
                        val tlvLen = marker and 0x1F
                        if (pos + tlvLen > payloadLen) return null
                        val value = payloadWithChecksum.copyOfRange(pos, pos + tlvLen)
                        pos += tlvLen
                        tlvs.add(TLV(tlvType, value))
                        when (tlvType) {
                            0 -> {
                                if (tlvLen != 2) return null
                                model = ((value[0].toInt() and 0xFF) shl 8) or (value[1].toInt() and 0xFF)
                            }
                            1, 2, 3 -> {
                                if (tlvLen <= 0) return null
                                serialBytes = value
                            }
                        }
                    }
                }

                else -> return null
            }

            return NinebotBLEAdvertisement(
                manufacturerIDOnAir = onAirID,
                protocolVersion = version,
                modelCode = model,
                advertisedSNBytes = serialBytes,
                rawTLVs = tlvs,
                isPowerConnected = powerConnected
            )
        }
    }
}

/** Accumulates split Advertisement + Scan Response packets for one BLE device during scanning. */
data class NinebotDiscoveryEvidence(
    val advertisement: NinebotBLEAdvertisement? = null,
    val localName: String = "",
    val advertisesNUS: Boolean = false,
    val isConnectable: Boolean = false
) {
    fun merged(
        localName: String?,
        advertisesNUS: Boolean,
        advertisement: NinebotBLEAdvertisement?,
        isConnectable: Boolean?
    ): NinebotDiscoveryEvidence {
        val nextName = localName?.trim()?.takeIf { it.isNotEmpty() } ?: this.localName
        val nextNUS = this.advertisesNUS || advertisesNUS
        var nextConnectable = this.isConnectable || (isConnectable == true)
        var nextAdv = this.advertisement
        if (advertisement != null) {
            if (isConnectable == null) {
                nextConnectable = true
            }
            if (nextAdv == null || nextAdv.supportsLocalPairing || !advertisement.supportsLocalPairing) {
                nextAdv = advertisement
            }
        }
        return NinebotDiscoveryEvidence(
            advertisement = nextAdv,
            localName = nextName,
            advertisesNUS = nextNUS,
            isConnectable = nextConnectable
        )
    }
}
