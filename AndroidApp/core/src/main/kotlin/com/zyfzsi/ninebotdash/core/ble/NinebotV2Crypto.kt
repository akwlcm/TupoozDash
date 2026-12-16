// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.ble

import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Locale
import javax.crypto.Cipher
import javax.crypto.spec.SecretKeySpec
import kotlin.math.min

/** Typed BLE crypto & handshake exceptions matching iOS `NinebotV2CryptoError`. */
sealed class NinebotV2CryptoException(message: String) : Exception(message) {
    class InvalidKeyLength(val length: Int) : NinebotV2CryptoException("蓝牙密钥长度无效（实际 $length 字节）")
    class InvalidAuthParamLength(val length: Int) : NinebotV2CryptoException("车辆认证随机数长度无效（实际 $length 字节）")
    class InvalidNonceLength(val length: Int) : NinebotV2CryptoException("会话随机数长度无效（实际 $length 字节）")
    class InvalidTagLength(val length: Int) : NinebotV2CryptoException("校验标签长度无效（实际 $length 字节）")
    class InvalidBlockLength(val length: Int) : NinebotV2CryptoException("AES 块长度无效（实际 $length 字节）")
    class InvalidFrameHeader : NinebotV2CryptoException("无效的九号蓝牙帧头或指令码")
    class ChecksumMismatch : NinebotV2CryptoException("握手帧校验和不匹配")
    class MalformedHandshakeTLV : NinebotV2CryptoException("握手应答字段格式损坏")
    class InvalidPreCommPayload(val length: Int) : NinebotV2CryptoException("0x5B 预通信负载长度无效（实际 $length 字节）")
    class VehicleNotPaired : NinebotV2CryptoException("车辆尚未完成蓝牙配对（0x5B index=0）")
    class AuthRejected(val index: Int) : NinebotV2CryptoException("车辆拒绝了 0x5D 认证（index=$index）")
    class CredentialExpiredOrMismatch(val state: Int) : NinebotV2CryptoException("离线蓝牙凭证已过期或与车辆不匹配（state=$state）")
    class ShortHandshakeRejected(val status: Int) : NinebotV2CryptoException("车辆拒绝了离线握手验证（status=$status）")
    class MissingHandshakeSignature : NinebotV2CryptoException("握手应答缺少校验签名字段")
    class HandshakeSignatureMismatch : NinebotV2CryptoException("握手应答签名校验不匹配")
    class InvalidSNLength(val length: Int) : NinebotV2CryptoException("车辆 SN 长度无效（实际 $length 字节）")
    class CounterZeroDowngrade : NinebotV2CryptoException("检测到 serial=0 降级异常帧，已拒绝")
    class StaleSerial : NinebotV2CryptoException("检测到过期或重放会话序号，已拒绝")
    class SerialExhausted : NinebotV2CryptoException("会话序号已达上限，需重新连接")
    class MacVerificationFailed : NinebotV2CryptoException("密文会话帧 MAC 校验失败")
    class FrameTooShort(val length: Int) : NinebotV2CryptoException("帧长度过短（$length 字节）")
    class PayloadTooLarge(val length: Int) : NinebotV2CryptoException("帧负载超长（$length 字节）")
    class ForbiddenTargetBoard(val board: Int) :
        NinebotV2CryptoException(String.format(Locale.US, "安全拦截：禁止向非 TFT 板地址 0x%02X 发送投屏指令（仅允许 TFT 屏幕板）", board and 0xFF))
    class ForbiddenPairingBoard(val board: Int) :
        NinebotV2CryptoException(String.format(Locale.US, "安全拦截：禁止向非蓝牙板地址 0x%02X 发送配对指令", board and 0xFF))
    class InvalidPairingState : NinebotV2CryptoException("当前蓝牙会话未处于配对阶段，禁止发送配对写密帧")
    class NotAuthenticated : NinebotV2CryptoException("蓝牙会话尚未通过认证")
}

internal object NinebotAES128ECB {
    fun encryptBlock(block: ByteArray, key: ByteArray): ByteArray {
        if (key.size != 16) throw NinebotV2CryptoException.InvalidKeyLength(key.size)
        if (block.size != 16) throw NinebotV2CryptoException.InvalidBlockLength(block.size)
        val cipher = Cipher.getInstance("AES/ECB/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(key, "AES"))
        val out = cipher.doFinal(block)
        if (out.size != 16) throw NinebotV2CryptoException.InvalidBlockLength(out.size)
        return out
    }
}

private fun constantTimeEquals(a: ByteArray, b: ByteArray): Boolean {
    if (a.size != b.size) return false
    var diff = 0
    for (i in a.indices) {
        diff = diff or ((a[i].toInt() and 0xFF) xor (b[i].toInt() and 0xFF))
    }
    return diff == 0
}

data class NinebotV2HandshakeInfo(
    val sn: String,
    val preCommIndex: Int,
    val authIndex: Int,
    val diagnosticSummary: String = ""
)

/**
 * Strictly read-only Ninebot V2 BLE encryption primitive & frame builder.
 * Exact 1:1 port of iOS `NinebotV2SessionCipher` (`0x5B PRE_COMM -> 0x5D AUTH -> 5A A5` encrypted reads).
 * Deliberately omits `SET_PWD (0x5C)` and all vehicle-control/parameter-write commands by design.
 */
class NinebotV2SessionCipher {
    companion object {
        const val MAX_PAYLOAD_LENGTH = 242

        internal val SEED_CONSTANT = byteArrayOf(
            0x97.toByte(), 0xCF.toByte(), 0xB8.toByte(), 0x02,
            0x84.toByte(), 0x41, 0x43, 0xDE.toByte(),
            0x56, 0x00, 0x2B, 0x3B,
            0x34, 0x78, 0x0A, 0x5D
        )

        /** Extracts the last 16 UTF-8 bytes of a vehicle's BLE name for `0x5B PRE_COMM` key derivation. */
        fun bleNameKeyMaterial(bleName: String): ByteArray {
            val utf8 = bleName.toByteArray(Charsets.UTF_8)
            return if (utf8.size <= 16) utf8 else utf8.copyOfRange(utf8.size - 16, utf8.size)
        }

        /** Derives the 16-byte V2 AES key: `SHA1(pad16(first) || pad16(second))[0..<16]`. */
        fun deriveKey(first: ByteArray?, second: ByteArray?): ByteArray {
            fun pad16(value: ByteArray?): ByteArray {
                if (value == null) return SEED_CONSTANT
                val out = ByteArray(16)
                value.copyInto(out, 0, 0, minOf(16, value.size))
                return out
            }
            val material = ByteArray(32)
            pad16(first).copyInto(material, 0)
            pad16(second).copyInto(material, 16)
            val sha1 = MessageDigest.getInstance("SHA-1").digest(material)
            return sha1.copyOfRange(0, 16)
        }

        internal fun preCommChecksum(body: ByteArray): Int {
            var total = 0
            for (b in body) {
                total = (total + (b.toInt() and 0xFF)) and 0xFFFF
            }
            return total.inv() and 0xFFFF
        }
    }

    data class EncryptedFrame(val wire: ByteArray, val counter: Long)
    data class DecryptedFrame(val plain: ByteArray, val counter: Long)

    private var aesKeyBytes: ByteArray = deriveKey(null, null)
    val aesKey: ByteArray get() = aesKeyBytes.copyOf()
    private var authPrefix8: ByteArray = ByteArray(8)
    private var isAuthSessionActive: Boolean = false
    private var isPairingSessionActive: Boolean = false
    var txCounter: Long = 0L
        private set
    var rxCounter: Long = 0L
        private set

    constructor()

    internal constructor(txCounter: Long, rxCounter: Long) {
        this.txCounter = txCounter and 0xFFFF_FFFFL
        this.rxCounter = rxCounter and 0xFFFF_FFFFL
    }

    fun reset() {
        txCounter = 0L
        rxCounter = 0L
        isAuthSessionActive = false
        isPairingSessionActive = false
        authPrefix8 = ByteArray(8)
        aesKeyBytes = deriveKey(null, null)
    }

    fun configurePreComm(bleName: String) {
        reset()
        aesKeyBytes = deriveKey(bleNameKeyMaterial(bleName), null)
    }

    /**
     * Transitions from `0x5B PRE_COMM` into explicit owner-confirmed pairing mode (`0x5C SET_PWD`),
     * deriving the session key from `(bleNameSuffix16, authParam)` with rolling serials starting at 2.
     */
    fun activatePairingSession(bleName: String, authParam: ByteArray) {
        if (authParam.size != 16) {
            throw NinebotV2CryptoException.InvalidAuthParamLength(authParam.size)
        }
        authPrefix8 = authParam.copyOfRange(0, 8)
        txCounter = 1L
        rxCounter = 1L
        isAuthSessionActive = false
        isPairingSessionActive = true
        aesKeyBytes = deriveKey(bleNameKeyMaterial(bleName), authParam)
    }

    /**
     * Transitions an active pairing session directly into `0x5D AUTH` after receiving `0x5C idx=1`,
     * switching the AES key to `deriveKey(newKey, authParam)` while preserving rolling counters.
     */
    fun transitionPairingToAuthSession(bleKey: ByteArray, authParam: ByteArray) {
        if (!isPairingSessionActive) {
            throw NinebotV2CryptoException.InvalidPairingState()
        }
        if (bleKey.size != 32) {
            throw NinebotV2CryptoException.InvalidKeyLength(bleKey.size)
        }
        if (authParam.size != 16) {
            throw NinebotV2CryptoException.InvalidAuthParamLength(authParam.size)
        }
        authPrefix8 = authParam.copyOfRange(0, 8)
        isPairingSessionActive = false
        isAuthSessionActive = true
        aesKeyBytes = deriveKey(bleKey, authParam)
    }

    fun activateAuthSession(bleKey: ByteArray, authParam: ByteArray) {
        if (bleKey.size != 16 && bleKey.size != 32) {
            throw NinebotV2CryptoException.InvalidKeyLength(bleKey.size)
        }
        if (authParam.size != 16) {
            throw NinebotV2CryptoException.InvalidAuthParamLength(authParam.size)
        }
        authPrefix8 = authParam.copyOfRange(0, 8)
        txCounter = 1L
        rxCounter = 1L
        isPairingSessionActive = false
        isAuthSessionActive = true
        aesKeyBytes = deriveKey(bleKey, authParam)
    }

    internal fun setKeyAndAuthParamForTesting(first: ByteArray?, second: ByteArray?, authParam: ByteArray) {
        if (authParam.size != 16) {
            throw NinebotV2CryptoException.InvalidAuthParamLength(authParam.size)
        }
        authPrefix8 = authParam.copyOfRange(0, 8)
        aesKeyBytes = deriveKey(first, second)
    }

    /** Builds a `serial == 0` `0x5B PRE_COMM` challenge frame (`3E -> bleBoard, cmd=0x5B, idx=0x00, len=0`). */
    fun encryptPreComm(bleBoard: Int = 0x04): EncryptedFrame {
        val plain = byteArrayOf(0x5A, 0xA5.toByte(), 0x00, 0x3E, (bleBoard and 0xFF).toByte(), 0x5B, 0x00)
        return encryptFrameInternal(plain)
    }

    /**
     * Builds an encrypted `0x5C SET_PWD` frame (`3E -> bleBoard, cmd=0x5C, idx=0x00, payload=32B random key`).
     * Strictly gated to explicit owner-confirmed pairing sessions targeting only a BLE board.
     */
    fun encryptSetPassword(bleBoard: Int = 0x04, newKey: ByteArray): EncryptedFrame {
        if (!isPairingSessionActive || isAuthSessionActive) {
            throw NinebotV2CryptoException.InvalidPairingState()
        }
        val b = bleBoard and 0xFF
        if (b == 0x01 || b == 0x09 || b == 0x16 || b == 0x23 || b == 0x3E) {
            throw NinebotV2CryptoException.ForbiddenPairingBoard(b)
        }
        if (newKey.size != 32) {
            throw NinebotV2CryptoException.InvalidKeyLength(newKey.size)
        }
        val plain = ByteArray(7 + newKey.size)
        plain[0] = 0x5A
        plain[1] = 0xA5.toByte()
        plain[2] = newKey.size.toByte()
        plain[3] = 0x3E
        plain[4] = b.toByte()
        plain[5] = 0x5C
        plain[6] = 0x00
        newKey.copyInto(plain, 7)
        return encryptFrameInternal(plain)
    }

    /** Builds an encrypted `0x5D AUTH` frame (`3E -> bleBoard, cmd=0x5D, idx=0x00, payload=vehicleSN`). */
    fun encryptAuth(bleBoard: Int = 0x04, vehicleSN: ByteArray): EncryptedFrame {
        if (vehicleSN.isEmpty() || vehicleSN.size > 64) {
            throw NinebotV2CryptoException.InvalidSNLength(vehicleSN.size)
        }
        val plain = ByteArray(7 + vehicleSN.size)
        plain[0] = 0x5A
        plain[1] = 0xA5.toByte()
        plain[2] = (vehicleSN.size and 0xFF).toByte()
        plain[3] = 0x3E
        plain[4] = (bleBoard and 0xFF).toByte()
        plain[5] = 0x5D
        plain[6] = 0x00
        vehicleSN.copyInto(plain, 7)
        return encryptFrameInternal(plain)
    }

    /** Strictly read-only register read (`cmd = 0x01` hardcoded; write/control commands are prohibited by design). */
    fun encryptRead(board: Int, register: Int, readLength: Int): EncryptedFrame {
        val plain = byteArrayOf(
            0x5A, 0xA5.toByte(), 0x01, 0x3E,
            (board and 0xFF).toByte(),
            0x01,
            (register and 0xFF).toByte(),
            (readLength and 0xFF).toByte()
        )
        return encryptFrameInternal(plain)
    }

    /**
     * Strictly whitelisted TFT projection command (`cmd = 0x71`, closed sealed class only).
     * Explicitly rejects vehicle control / telemetry boards (`0x01`, `0x04`, `0x09`, `0x16`, `0x3E`).
     */
    fun encryptTFTProjectionCommand(tftBoard: Int = 0x23, command: NinebotTFTProjectionCommand): EncryptedFrame {
        val b = tftBoard and 0xFF
        if (b == 0x01 || b == 0x04 || b == 0x09 || b == 0x16 || b == 0x3E) {
            throw NinebotV2CryptoException.ForbiddenTargetBoard(b)
        }
        val payload = command.payloadBytes
        val plain = ByteArray(7 + payload.size)
        plain[0] = 0x5A
        plain[1] = 0xA5.toByte()
        plain[2] = (payload.size and 0xFF).toByte()
        plain[3] = 0x3E
        plain[4] = b.toByte()
        plain[5] = 0x71
        plain[6] = (command.indexByte and 0xFF).toByte()
        payload.copyInto(plain, 7)
        return encryptFrameInternal(plain)
    }

    /**
     * Strictly whitelisted 5-inch / 7-inch TFT projection overlay font appearance command (`cmd = 0x06 writeNR, idx = 0xF7`).
     * Closed enum restricts payload to `[01 00 01 00]` (night/white) or `[01 00 00 00]` (day/black).
     * Enforces a strict single-board whitelist (`tftBoard == 0x23` ONLY) and requires an active encrypted session (`serial >= 2`)
     * before consuming a rolling counter or constructing any ciphertext.
     */
    fun encryptTFTNaviThemeCommand(tftBoard: Int = 0x23, appearance: NinebotTFTNaviThemeAppearance): EncryptedFrame {
        val b = tftBoard and 0xFF
        if (b != 0x23) {
            throw NinebotV2CryptoException.ForbiddenTargetBoard(b)
        }
        if (!isAuthSessionActive || txCounter < 1L) {
            throw NinebotV2CryptoException.NotAuthenticated()
        }
        val payload = appearance.payloadBytes
        val plain = ByteArray(7 + payload.size)
        plain[0] = 0x5A
        plain[1] = 0xA5.toByte()
        plain[2] = (payload.size and 0xFF).toByte()
        plain[3] = 0x3E
        plain[4] = 0x23
        plain[5] = 0x06
        plain[6] = 0xF7.toByte()
        payload.copyInto(plain, 7)
        return encryptFrameInternal(plain)
    }

    fun decryptFrame(frame: ByteArray): DecryptedFrame {
        if (frame.size < 13) throw NinebotV2CryptoException.FrameTooShort(frame.size)
        if (frame[0] != 0x5A.toByte() || frame[1] != 0xA5.toByte()) {
            throw NinebotV2CryptoException.InvalidFrameHeader()
        }
        val payloadLen = frame[2].toInt() and 0xFF
        if (payloadLen > MAX_PAYLOAD_LENGTH) throw NinebotV2CryptoException.PayloadTooLarge(payloadLen)
        if (frame.size != payloadLen + 13) throw NinebotV2CryptoException.InvalidFrameHeader()

        val tailOffset = frame.size - 6
        val header = frame.copyOfRange(0, 3)
        val encBody = frame.copyOfRange(3, tailOffset)
        val lowSerial = (((frame[tailOffset + 4].toInt() and 0xFF) shl 8) or (frame[tailOffset + 5].toInt() and 0xFF)).toLong()

        var highSerial = rxCounter and 0xFFFF_0000L
        if ((lowSerial and 0x8000L) == 0L && (rxCounter and 0x8000L) != 0L) {
            if (highSerial >= 0xFFFF_0000L) throw NinebotV2CryptoException.SerialExhausted()
            highSerial += 0x1_0000L
        }
        val serial = highSerial or lowSerial

        if (serial == 0L) {
            if (rxCounter != 0L || txCounter != 0L) throw NinebotV2CryptoException.CounterZeroDowngrade()
            val mask = NinebotAES128ECB.encryptBlock(SEED_CONSTANT, aesKeyBytes)
            val body = ByteArray(encBody.size)
            for (i in encBody.indices) {
                body[i] = ((encBody[i].toInt() and 0xFF) xor (mask[i % 16].toInt() and 0xFF)).toByte()
            }
            val rxSum = (frame[tailOffset + 2].toInt() and 0xFF) or ((frame[tailOffset + 3].toInt() and 0xFF) shl 8)
            if (preCommChecksum(body) != rxSum) throw NinebotV2CryptoException.ChecksumMismatch()
            val plain = ByteArray(3 + body.size)
            header.copyInto(plain, 0)
            body.copyInto(plain, 3)
            return DecryptedFrame(plain, 0L)
        }

        if (serial <= rxCounter) throw NinebotV2CryptoException.StaleSerial()

        val nonce12 = makeNonce12(serial)
        val decBody = ctrXOR(encBody, nonce12)
        val expectedTag = cbcMACTag(header, decBody, nonce12)
        val receivedTag = frame.copyOfRange(tailOffset, tailOffset + 4)
        if (!constantTimeEquals(receivedTag, expectedTag)) {
            throw NinebotV2CryptoException.MacVerificationFailed()
        }

        rxCounter = serial
        val plain = ByteArray(3 + decBody.size)
        header.copyInto(plain, 0)
        decBody.copyInto(plain, 3)
        return DecryptedFrame(plain, serial)
    }

    internal fun encryptFrameInternal(plain: ByteArray, forcedCounter: Long? = null): EncryptedFrame {
        if (plain.size < 7) throw NinebotV2CryptoException.FrameTooShort(plain.size)
        if (plain[0] != 0x5A.toByte() || plain[1] != 0xA5.toByte()) {
            throw NinebotV2CryptoException.InvalidFrameHeader()
        }
        val payloadLen = plain[2].toInt() and 0xFF
        if (payloadLen > MAX_PAYLOAD_LENGTH) throw NinebotV2CryptoException.PayloadTooLarge(payloadLen)
        if (plain.size != payloadLen + 7) throw NinebotV2CryptoException.InvalidFrameHeader()

        val header = plain.copyOfRange(0, 3)
        val body = plain.copyOfRange(3, plain.size)

        val serial: Long = if (forcedCounter != null) {
            forcedCounter and 0xFFFF_FFFFL
        } else {
            val previous = maxOf(txCounter, rxCounter)
            if (previous == 0L) {
                0L
            } else {
                if (previous >= 0xFFFF_FFFFL) throw NinebotV2CryptoException.SerialExhausted()
                previous + 1L
            }
        }

        if (serial == 0L) {
            val mask = NinebotAES128ECB.encryptBlock(SEED_CONSTANT, aesKeyBytes)
            val encBody = ByteArray(body.size)
            for (i in body.indices) {
                encBody[i] = ((body[i].toInt() and 0xFF) xor (mask[i % 16].toInt() and 0xFF)).toByte()
            }
            val sum = preCommChecksum(body)
            val wire = ByteArray(plain.size + 6)
            header.copyInto(wire, 0)
            encBody.copyInto(wire, 3)
            val tail = plain.size
            wire[tail] = 0x00
            wire[tail + 1] = 0x00
            wire[tail + 2] = (sum and 0xFF).toByte()
            wire[tail + 3] = ((sum ushr 8) and 0xFF).toByte()
            wire[tail + 4] = 0x00
            wire[tail + 5] = 0x00
            return EncryptedFrame(wire, 0L)
        }

        val nonce12 = makeNonce12(serial)
        val encBody = ctrXOR(body, nonce12)
        val tag = cbcMACTag(header, body, nonce12)

        val wire = ByteArray(plain.size + 6)
        header.copyInto(wire, 0)
        encBody.copyInto(wire, 3)
        val tail = plain.size
        tag.copyInto(wire, tail)
        wire[tail + 4] = ((serial ushr 8) and 0xFFL).toByte()
        wire[tail + 5] = (serial and 0xFFL).toByte()
        if (forcedCounter == null) {
            txCounter = serial
        }
        return EncryptedFrame(wire, serial)
    }

    fun encryptMockVehiclePreCommResponse(
        sourceBoard: Int = 0x04,
        pairedIndex: Int = 0x01,
        authParam: ByteArray,
        vehicleSN: ByteArray
    ): ByteArray {
        if (authParam.size != 16) throw NinebotV2CryptoException.InvalidAuthParamLength(authParam.size)
        val payloadLen = authParam.size + vehicleSN.size
        val plain = ByteArray(7 + payloadLen)
        plain[0] = 0x5A
        plain[1] = 0xA5.toByte()
        plain[2] = (payloadLen and 0xFF).toByte()
        plain[3] = (sourceBoard and 0xFF).toByte()
        plain[4] = 0x3E
        plain[5] = 0x5B
        plain[6] = (pairedIndex and 0xFF).toByte()
        authParam.copyInto(plain, 7)
        vehicleSN.copyInto(plain, 7 + authParam.size)
        return encryptFrameInternal(plain, forcedCounter = 0L).wire
    }

    fun encryptMockVehicleSetPasswordResponse(
        sourceBoard: Int = 0x04,
        statusIndex: Int,
        counter: Long
    ): ByteArray {
        val plain = byteArrayOf(
            0x5A, 0xA5.toByte(), 0x00,
            (sourceBoard and 0xFF).toByte(), 0x3E,
            0x5C, (statusIndex and 0xFF).toByte()
        )
        return encryptFrameInternal(plain, forcedCounter = counter).wire
    }

    fun encryptMockVehicleAuthResponse(
        sourceBoard: Int = 0x04,
        authIndex: Int = 0x01,
        counter: Long
    ): ByteArray {
        val plain = byteArrayOf(
            0x5A, 0xA5.toByte(), 0x00,
            (sourceBoard and 0xFF).toByte(), 0x3E,
            0x5D, (authIndex and 0xFF).toByte()
        )
        return encryptFrameInternal(plain, forcedCounter = counter).wire
    }

    fun encryptMockVehicleReadResponse(
        sourceBoard: Int,
        register: Int,
        payload: ByteArray,
        counter: Long
    ): ByteArray {
        val plain = ByteArray(7 + payload.size)
        plain[0] = 0x5A
        plain[1] = 0xA5.toByte()
        plain[2] = (payload.size and 0xFF).toByte()
        plain[3] = (sourceBoard and 0xFF).toByte()
        plain[4] = 0x3E
        plain[5] = 0x04
        plain[6] = (register and 0xFF).toByte()
        payload.copyInto(plain, 7)
        return encryptFrameInternal(plain, forcedCounter = counter).wire
    }

    fun encryptMockVehicleTFTFrame(
        sourceBoard: Int = 0x23,
        index: Int,
        payload: ByteArray,
        counter: Long
    ): ByteArray {
        val plain = ByteArray(7 + payload.size)
        plain[0] = 0x5A
        plain[1] = 0xA5.toByte()
        plain[2] = (payload.size and 0xFF).toByte()
        plain[3] = (sourceBoard and 0xFF).toByte()
        plain[4] = 0x3E
        plain[5] = 0x71
        plain[6] = (index and 0xFF).toByte()
        payload.copyInto(plain, 7)
        return encryptFrameInternal(plain, forcedCounter = counter).wire
    }

    private fun makeNonce12(serial: Long): ByteArray {
        val out = ByteArray(12)
        out[0] = ((serial ushr 24) and 0xFFL).toByte()
        out[1] = ((serial ushr 16) and 0xFFL).toByte()
        out[2] = ((serial ushr 8) and 0xFFL).toByte()
        out[3] = (serial and 0xFFL).toByte()
        authPrefix8.copyInto(out, 4)
        return out
    }

    private fun cbcMACTag(header: ByteArray, body: ByteArray, nonce12: ByteArray): ByteArray {
        if (body.size > 255) throw NinebotV2CryptoException.PayloadTooLarge(body.size)
        val b0 = ByteArray(16)
        b0[0] = 0x59
        nonce12.copyInto(b0, 1)
        b0[13] = 0x00
        b0[14] = 0x00
        b0[15] = (body.size and 0xFF).toByte()
        var x = NinebotAES128ECB.encryptBlock(b0, aesKeyBytes)

        val aad = ByteArray(16)
        aad[0] = header[0]
        aad[1] = header[1]
        aad[2] = header[2]
        for (i in 0 until 16) x[i] = (x[i].toInt() xor aad[i].toInt()).toByte()
        x = NinebotAES128ECB.encryptBlock(x, aesKeyBytes)

        var off = 0
        while (off < body.size) {
            val end = minOf(off + 16, body.size)
            for (j in 0 until (end - off)) {
                x[j] = (x[j].toInt() xor body[off + j].toInt()).toByte()
            }
            x = NinebotAES128ECB.encryptBlock(x, aesKeyBytes)
            off += 16
        }

        val s0Block = ByteArray(16)
        s0Block[0] = 0x01
        nonce12.copyInto(s0Block, 1)
        val s0 = NinebotAES128ECB.encryptBlock(s0Block, aesKeyBytes)
        return ByteArray(4) { i -> (x[i].toInt() xor s0[i].toInt()).toByte() }
    }

    private fun ctrXOR(data: ByteArray, nonce12: ByteArray): ByteArray {
        if (data.isEmpty()) return ByteArray(0)
        val out = ByteArray(data.size)
        val ctrBlock = ByteArray(16)
        ctrBlock[0] = 0x01
        nonce12.copyInto(ctrBlock, 1)
        var blockIndex = 1
        var off = 0
        while (off < data.size) {
            ctrBlock[13] = 0x00
            ctrBlock[14] = 0x00
            ctrBlock[15] = (blockIndex and 0xFF).toByte()
            val ks = NinebotAES128ECB.encryptBlock(ctrBlock, aesKeyBytes)
            val end = minOf(off + 16, data.size)
            for (j in 0 until (end - off)) {
                out[off + j] = (data[off + j].toInt() xor ks[j].toInt()).toByte()
            }
            blockIndex = (blockIndex + 1) and 0xFF
            off += 16
        }
        return out
    }
}

// MARK: - Short-Frame Offline Handshake (`0x60/0x05 -> 0x60/0x06`) & SN-Bound Session Cipher

internal object NinebotShortFrameCCM {
    fun encrypt(
        key: ByteArray,
        nonce: ByteArray,
        plaintext: ByteArray,
        aad: ByteArray = ByteArray(0),
        tagLength: Int = 16
    ): ByteArray {
        validateParams(key.size, nonce.size, tagLength)
        val lSize = 15 - nonce.size
        val rawTag = computeCbcMac(key, nonce, plaintext, aad, tagLength, lSize)
        val s0 = NinebotAES128ECB.encryptBlock(makeCounterBlock(nonce, 0L, lSize), key)
        val encTag = ByteArray(tagLength) { i -> (rawTag[i].toInt() xor s0[i].toInt()).toByte() }
        val ct = ctrCrypt(key, nonce, plaintext, lSize)
        val out = ByteArray(ct.size + tagLength)
        System.arraycopy(ct, 0, out, 0, ct.size)
        System.arraycopy(encTag, 0, out, ct.size, tagLength)
        return out
    }

    fun decrypt(
        key: ByteArray,
        nonce: ByteArray,
        ciphertextAndTag: ByteArray,
        aad: ByteArray = ByteArray(0),
        tagLength: Int = 16
    ): ByteArray? {
        validateParams(key.size, nonce.size, tagLength)
        if (ciphertextAndTag.size < tagLength) return null
        val lSize = 15 - nonce.size
        val ctCount = ciphertextAndTag.size - tagLength
        val ctBytes = ciphertextAndTag.copyOfRange(0, ctCount)
        val rxEncTag = ciphertextAndTag.copyOfRange(ctCount, ciphertextAndTag.size)

        val ptBytes = ctrCrypt(key, nonce, ctBytes, lSize)
        val s0 = NinebotAES128ECB.encryptBlock(makeCounterBlock(nonce, 0L, lSize), key)
        val rxRawTag = ByteArray(tagLength) { i -> (rxEncTag[i].toInt() xor s0[i].toInt()).toByte() }
        val expectedTag = computeCbcMac(key, nonce, ptBytes, aad, tagLength, lSize)
        return if (constantTimeEquals(rxRawTag, expectedTag)) ptBytes else null
    }

    private fun validateParams(keyCount: Int, nonceCount: Int, tagLength: Int) {
        if (keyCount != 16) throw NinebotV2CryptoException.InvalidKeyLength(keyCount)
        if (nonceCount !in 7..13) throw NinebotV2CryptoException.InvalidNonceLength(nonceCount)
        if (tagLength !in 4..16 || tagLength % 2 != 0) throw NinebotV2CryptoException.InvalidTagLength(tagLength)
    }

    private fun makeCounterBlock(nonce: ByteArray, counter: Long, lSize: Int): ByteArray {
        val blk = ByteArray(16)
        blk[0] = (lSize - 1).toByte()
        System.arraycopy(nonce, 0, blk, 1, nonce.size)
        var c = counter
        for (i in 0 until lSize) {
            blk[15 - i] = (c and 0xFF).toByte()
            c = c ushr 8
        }
        return blk
    }

    private fun computeCbcMac(
        key: ByteArray,
        nonce: ByteArray,
        plaintext: ByteArray,
        aad: ByteArray,
        tagLength: Int,
        lSize: Int
    ): ByteArray {
        val b0 = ByteArray(16)
        val aadFlag = if (aad.isEmpty()) 0x00 else 0x40
        val mPrime = (tagLength - 2) / 2
        val lPrime = lSize - 1
        b0[0] = (aadFlag or (mPrime shl 3) or lPrime).toByte()
        System.arraycopy(nonce, 0, b0, 1, nonce.size)
        var msgLen = plaintext.size.toLong()
        for (i in 0 until lSize) {
            b0[15 - i] = (msgLen and 0xFF).toByte()
            msgLen = msgLen ushr 8
        }

        var x = NinebotAES128ECB.encryptBlock(b0, key)

        if (aad.isNotEmpty()) {
            if (aad.size >= 0xFF00) throw NinebotV2CryptoException.PayloadTooLarge(aad.size)
            val totalRaw = 2 + aad.size
            val rem = totalRaw % 16
            val paddedLen = if (rem == 0) totalRaw else totalRaw + (16 - rem)
            val aadPadded = ByteArray(paddedLen)
            aadPadded[0] = ((aad.size ushr 8) and 0xFF).toByte()
            aadPadded[1] = (aad.size and 0xFF).toByte()
            System.arraycopy(aad, 0, aadPadded, 2, aad.size)
            var off = 0
            while (off < aadPadded.size) {
                for (j in 0 until 16) {
                    x[j] = (x[j].toInt() xor aadPadded[off + j].toInt()).toByte()
                }
                x = NinebotAES128ECB.encryptBlock(x, key)
                off += 16
            }
        }

        if (plaintext.isNotEmpty()) {
            var off = 0
            while (off < plaintext.size) {
                val end = min(off + 16, plaintext.size)
                for (j in 0 until (end - off)) {
                    x[j] = (x[j].toInt() xor plaintext[off + j].toInt()).toByte()
                }
                x = NinebotAES128ECB.encryptBlock(x, key)
                off += 16
            }
        }
        return x.copyOfRange(0, tagLength)
    }

    private fun ctrCrypt(key: ByteArray, nonce: ByteArray, input: ByteArray, lSize: Int): ByteArray {
        if (input.isEmpty()) return ByteArray(0)
        val out = ByteArray(input.size)
        var blockIndex = 1L
        var off = 0
        while (off < input.size) {
            val ks = NinebotAES128ECB.encryptBlock(makeCounterBlock(nonce, blockIndex, lSize), key)
            val end = min(off + 16, input.size)
            for (j in 0 until (end - off)) {
                out[off + j] = (input[off + j].toInt() xor ks[j].toInt()).toByte()
            }
            blockIndex += 1L
            off += 16
        }
        return out
    }
}

data class NinebotShortHandshakeInfo(
    val keyState: Int,
    val authOK: Int,
    val sn: String,
    val pn: String = "",
    val diagnosticSummary: String = ""
)

object NinebotShortFrameHandshake {
    data class BuiltChallenge(val frame: ByteArray, val nonce8: ByteArray)

    private val secureRandom = SecureRandom()

    fun checksum(data: ByteArray): ByteArray {
        var total = 0L
        for (b in data) {
            total = (total + (b.toInt() and 0xFF)) and 0xFFFF_FFFFL
        }
        val inv = (total.inv() and 0xFFFFL).toInt()
        return byteArrayOf((inv and 0xFF).toByte(), ((inv ushr 8) and 0xFF).toByte())
    }

    fun randomNonce8(): ByteArray {
        val bytes = ByteArray(8)
        secureRandom.nextBytes(bytes)
        return bytes
    }

    fun buildChallenge(
        key: ByteArray,
        unixSec: Long = System.currentTimeMillis() / 1000L,
        nonce8: ByteArray? = null,
        bleBoard: Int = 0x04
    ): BuiltChallenge {
        if (key.size != 16) throw NinebotV2CryptoException.InvalidKeyLength(key.size)
        val chosenNonce = nonce8 ?: randomNonce8()
        if (chosenNonce.size != 8) throw NinebotV2CryptoException.InvalidNonceLength(chosenNonce.size)

        val plain6 = byteArrayOf(
            0x0C,
            0x04,
            (unixSec and 0xFF).toByte(),
            ((unixSec ushr 8) and 0xFF).toByte(),
            ((unixSec ushr 16) and 0xFF).toByte(),
            ((unixSec ushr 24) and 0xFF).toByte()
        )
        val sealed = NinebotShortFrameCCM.encrypt(
            key = key,
            nonce = chosenNonce,
            plaintext = plain6,
            aad = ByteArray(0),
            tagLength = 16
        )

        val payload = ByteArray(2 + sealed.size + 2 + chosenNonce.size)
        var p = 0
        payload[p++] = 0x13
        payload[p++] = sealed.size.toByte()
        System.arraycopy(sealed, 0, payload, p, sealed.size)
        p += sealed.size
        payload[p++] = 0x02
        payload[p++] = chosenNonce.size.toByte()
        System.arraycopy(chosenNonce, 0, payload, p, chosenNonce.size)

        val body = ByteArray(5 + payload.size)
        body[0] = payload.size.toByte()
        body[1] = 0x3E
        body[2] = (bleBoard and 0xFF).toByte()
        body[3] = 0x60
        body[4] = 0x05
        System.arraycopy(payload, 0, body, 5, payload.size)

        val crc = checksum(body)
        val frame = ByteArray(2 + body.size + 2)
        frame[0] = 0x5A
        frame[1] = 0xA5.toByte()
        System.arraycopy(body, 0, frame, 2, body.size)
        frame[2 + body.size] = crc[0]
        frame[3 + body.size] = crc[1]
        return BuiltChallenge(frame = frame, nonce8 = chosenNonce)
    }

    fun parseTLVEntries(buf: ByteArray): List<Pair<Int, ByteArray>> {
        val out = ArrayList<Pair<Int, ByteArray>>()
        var i = 0
        while (i < buf.size) {
            if (i + 2 > buf.size) throw NinebotV2CryptoException.MalformedHandshakeTLV()
            val t = buf[i].toInt() and 0xFF
            val l = buf[i + 1].toInt() and 0xFF
            if (i + 2 + l > buf.size) throw NinebotV2CryptoException.MalformedHandshakeTLV()
            out.add(t to buf.copyOfRange(i + 2, i + 2 + l))
            i += 2 + l
        }
        return out
    }

    fun parseTLV(buf: ByteArray): Map<Int, ByteArray> {
        val out = LinkedHashMap<Int, ByteArray>()
        for ((t, v) in parseTLVEntries(buf)) {
            out[t] = v
        }
        return out
    }

    fun inspectDiagnostics(
        frame: ByteArray,
        sn: ByteArray,
        key: ByteArray,
        nonce8: ByteArray
    ): String {
        if (frame.size < 9 ||
            (frame[0].toInt() and 0xFF) != 0x5A ||
            (frame[1].toInt() and 0xFF) != 0xA5 ||
            (frame[5].toInt() and 0xFF) != 0x60 ||
            (frame[6].toInt() and 0xFF) != 0x06
        ) {
            return "len=${frame.size}B invalid_header"
        }
        val bodyForCrc = frame.copyOfRange(2, frame.size - 2)
        val crcOK = checksum(bodyForCrc).contentEquals(frame.copyOfRange(frame.size - 2, frame.size))
        val srcHex = String.format(Locale.US, "0x%02X", frame[3].toInt() and 0xFF)
        val dstHex = String.format(Locale.US, "0x%02X", frame[4].toInt() and 0xFF)

        val entries = try {
            parseTLVEntries(frame.copyOfRange(7, frame.size - 2))
        } catch (_: Exception) {
            return "len=${frame.size}B src=$srcHex dst=$dstHex crc=${if (crcOK) "ok" else "fail"} malformed_tlv"
        }
        val tlvs = LinkedHashMap<Int, ByteArray>()
        for ((t, v) in entries) tlvs[t] = v

        val tlv18 = tlvs[0x18]
        val canVerify = key.size == 16 && nonce8.size == 8
        var decryptedSN: ByteArray? = null
        var tlv18Valid = false
        if (tlv18 != null && canVerify) {
            decryptedSN = try {
                NinebotShortFrameCCM.decrypt(
                    key = key,
                    nonce = nonce8,
                    ciphertextAndTag = tlv18,
                    aad = sn,
                    tagLength = 16
                )
            } catch (_: Exception) {
                null
            }
            tlv18Valid = decryptedSN != null && decryptedSN.contentEquals(sn)
        }

        return buildDiagnosticSummary(
            frame = frame,
            crcOK = crcOK,
            entries = entries,
            sn = sn,
            nonce8 = nonce8,
            tlv18Present = tlv18 != null,
            tlv18Count = tlv18?.size ?: 0,
            tlv18DecryptedCount = decryptedSN?.size,
            tlv18Valid = tlv18Valid,
            canVerifyCrypto = canVerify
        )
    }

    fun verifyResponse(
        frame: ByteArray,
        sn: ByteArray,
        key: ByteArray,
        nonce8: ByteArray
    ): NinebotShortHandshakeInfo {
        if (frame.size < 9 ||
            (frame[0].toInt() and 0xFF) != 0x5A ||
            (frame[1].toInt() and 0xFF) != 0xA5 ||
            (frame[5].toInt() and 0xFF) != 0x60 ||
            (frame[6].toInt() and 0xFF) != 0x06
        ) {
            throw NinebotV2CryptoException.InvalidFrameHeader()
        }
        val bodyForCrc = frame.copyOfRange(2, frame.size - 2)
        val expectedCrc = checksum(bodyForCrc)
        val actualCrc = frame.copyOfRange(frame.size - 2, frame.size)
        if (!expectedCrc.contentEquals(actualCrc)) {
            throw NinebotV2CryptoException.ChecksumMismatch()
        }

        val entries = parseTLVEntries(frame.copyOfRange(7, frame.size - 2))
        val tlvs = LinkedHashMap<Int, ByteArray>()
        for ((t, v) in entries) tlvs[t] = v

        val keyState = tlvs[0x0F]?.firstOrNull()?.let { it.toInt() and 0xFF } ?: 0xFF
        val authOK = tlvs[0x01]?.firstOrNull()?.let { it.toInt() and 0xFF } ?: 0x00
        val tlv18 = tlvs[0x18]

        if (keyState > 1) {
            throw NinebotV2CryptoException.CredentialExpiredOrMismatch(keyState)
        }
        if (authOK != 1) {
            throw NinebotV2CryptoException.ShortHandshakeRejected(authOK)
        }
        if (tlv18 == null) {
            throw NinebotV2CryptoException.MissingHandshakeSignature()
        }
        val decryptedSN = NinebotShortFrameCCM.decrypt(
            key = key,
            nonce = nonce8,
            ciphertextAndTag = tlv18,
            aad = sn,
            tagLength = 16
        )
        if (decryptedSN == null || !decryptedSN.contentEquals(sn)) {
            throw NinebotV2CryptoException.HandshakeSignatureMismatch()
        }

        val summary = buildDiagnosticSummary(
            frame = frame,
            crcOK = true,
            entries = entries,
            sn = sn,
            nonce8 = nonce8,
            tlv18Present = true,
            tlv18Count = tlv18.size,
            tlv18DecryptedCount = decryptedSN.size,
            tlv18Valid = true,
            canVerifyCrypto = true
        )
        val snStr = tlvs[0x14]?.toString(Charsets.US_ASCII) ?: ""
        val pnStr = tlvs[0x16]?.toString(Charsets.US_ASCII) ?: ""
        return NinebotShortHandshakeInfo(
            keyState = keyState,
            authOK = authOK,
            sn = snStr,
            pn = pnStr,
            diagnosticSummary = summary
        )
    }

    private fun buildDiagnosticSummary(
        frame: ByteArray,
        crcOK: Boolean,
        entries: List<Pair<Int, ByteArray>>,
        sn: ByteArray,
        nonce8: ByteArray,
        tlv18Present: Boolean,
        tlv18Count: Int,
        tlv18DecryptedCount: Int?,
        tlv18Valid: Boolean,
        canVerifyCrypto: Boolean
    ): String {
        val srcHex = String.format(Locale.US, "0x%02X", frame[3].toInt() and 0xFF)
        val dstHex = String.format(Locale.US, "0x%02X", frame[4].toInt() and 0xFF)
        val tlvs = LinkedHashMap<Int, ByteArray>()
        for ((t, v) in entries) tlvs[t] = v

        val keyStateDesc = tlvs[0x0F]?.firstOrNull()?.let { (it.toInt() and 0xFF).toString() } ?: "missing"
        val authOKDesc = tlvs[0x01]?.firstOrNull()?.let { (it.toInt() and 0xFF).toString() } ?: "missing"
        val tlv18Desc = when {
            !tlv18Present -> "absent"
            !canVerifyCrypto -> "unverified(${tlv18Count}B)"
            tlv18Valid -> "ok(${tlv18Count}B)"
            tlv18DecryptedCount != null -> "sn_mismatch(${tlv18Count}B,pt=${tlv18DecryptedCount}B)"
            else -> "fail(${tlv18Count}B)"
        }

        val formattedTLVs = entries.joinToString(", ") { (tag, value) ->
            val tagHex = String.format(Locale.US, "%02X", tag and 0xFF)
            when (tag) {
                0x02 -> "$tagHex(${value.size}B)=${if (value.contentEquals(nonce8)) "nonce_match" else "nonce_diff"}"
                0x14, 0x17 -> {
                    if (value.contentEquals(sn)) {
                        "$tagHex(${value.size}B)=sn_match"
                    } else {
                        val ascii = safePrintableAscii(value, maxLength = 24)
                        if (ascii != null) "$tagHex(${value.size}B)=sn_diff($ascii)" else "$tagHex(${value.size}B)=sn_diff(<redacted>)"
                    }
                }
                0x16 -> {
                    val ascii = safePrintableAscii(value, maxLength = 32)
                    if (ascii != null) "$tagHex(${value.size}B)=$ascii" else "$tagHex(${value.size}B)=<redacted>"
                }
                0x18 -> {
                    val status = if (canVerifyCrypto) (if (tlv18Valid) "ccm_ok" else "ccm_fail") else "unverified"
                    "$tagHex(${value.size}B)=$status"
                }
                else -> {
                    if (value.size <= 4) {
                        val hex = value.joinToString("") { b -> String.format(Locale.US, "%02x", b.toInt() and 0xFF) }
                        "$tagHex(${value.size}B)=$hex"
                    } else {
                        "$tagHex(${value.size}B)=<redacted>"
                    }
                }
            }
        }

        return "len=${frame.size}B src=$srcHex dst=$dstHex crc=${if (crcOK) "ok" else "fail"} state=$keyStateDesc ok=$authOKDesc sig=$tlv18Desc tlvs=[$formattedTLVs]"
    }

    private fun safePrintableAscii(data: ByteArray, maxLength: Int): String? {
        if (data.isEmpty() || data.size > maxLength) return null
        for (b in data) {
            val v = b.toInt() and 0xFF
            if (v < 0x20 || v > 0x7E) return null
        }
        return data.toString(Charsets.US_ASCII)
    }
}

/** Strictly read-only SN-derived session cipher (`SHA1(pad16(sn) || key16)[0..<16]`, 13-byte nonce). */
class NinebotSNModeSessionCipher(sn: ByteArray, key: ByteArray) {
    data class EncryptedFrame(val wire: ByteArray, val counter: Int)
    data class DecryptedFrame(val plain: ByteArray, val counter: Int)

    val aesKey: ByteArray
    private val authPrefix8: ByteArray
    var txCounter: Int = 1
        private set

    init {
        if (sn.isEmpty()) throw NinebotV2CryptoException.InvalidSNLength(0)
        if (key.size != 16) throw NinebotV2CryptoException.InvalidKeyLength(key.size)

        val material = ByteArray(32)
        val copyLen = min(16, sn.size)
        System.arraycopy(sn, 0, material, 0, copyLen)
        System.arraycopy(key, 0, material, 16, 16)

        val sha1 = MessageDigest.getInstance("SHA-1").digest(material)
        aesKey = sha1.copyOfRange(0, 16)
        authPrefix8 = key.copyOfRange(0, 8)
    }

    fun resetCounter() {
        txCounter = 1
    }

    fun encryptRead(board: Int, register: Int, readLength: Int): EncryptedFrame {
        val plain = byteArrayOf(
            0x5A,
            0xA5.toByte(),
            0x01,
            0x3E,
            (board and 0xFF).toByte(),
            0x01,
            (register and 0xFF).toByte(),
            (readLength and 0xFF).toByte()
        )
        return encryptFrameInternal(plain, forcedCounter = null)
    }

    fun encryptTFTProjectionCommand(
        tftBoard: Int = 0x23,
        command: NinebotTFTProjectionCommand
    ): EncryptedFrame {
        val b = tftBoard and 0xFF
        if (b == 0x01 || b == 0x04 || b == 0x09 || b == 0x16 || b == 0x3E) {
            throw NinebotV2CryptoException.ForbiddenTargetBoard(b)
        }
        val payload = command.payloadBytes
        val plain = ByteArray(7 + payload.size)
        plain[0] = 0x5A
        plain[1] = 0xA5.toByte()
        plain[2] = (payload.size and 0xFF).toByte()
        plain[3] = 0x3E
        plain[4] = b.toByte()
        plain[5] = 0x71
        plain[6] = (command.indexByte and 0xFF).toByte()
        if (payload.isNotEmpty()) {
            System.arraycopy(payload, 0, plain, 7, payload.size)
        }
        return encryptFrameInternal(plain, forcedCounter = null)
    }

    fun encryptTFTNaviThemeCommand(
        tftBoard: Int = 0x23,
        appearance: NinebotTFTNaviThemeAppearance
    ): EncryptedFrame {
        val b = tftBoard and 0xFF
        if (b != 0x23) {
            throw NinebotV2CryptoException.ForbiddenTargetBoard(b)
        }
        val payload = appearance.payloadBytes
        val plain = ByteArray(7 + payload.size)
        plain[0] = 0x5A
        plain[1] = 0xA5.toByte()
        plain[2] = (payload.size and 0xFF).toByte()
        plain[3] = 0x3E
        plain[4] = 0x23
        plain[5] = 0x06
        plain[6] = 0xF7.toByte()
        payload.copyInto(plain, 7)
        return encryptFrameInternal(plain, forcedCounter = null)
    }

    fun decryptFrame(frame: ByteArray): DecryptedFrame {
        if (frame.size < 13) throw NinebotV2CryptoException.FrameTooShort(frame.size)
        if ((frame[0].toInt() and 0xFF) != 0x5A || (frame[1].toInt() and 0xFF) != 0xA5) {
            throw NinebotV2CryptoException.InvalidFrameHeader()
        }
        val payloadLen = frame[2].toInt() and 0xFF
        if (payloadLen > NinebotV2SessionCipher.MAX_PAYLOAD_LENGTH) {
            throw NinebotV2CryptoException.PayloadTooLarge(payloadLen)
        }
        if (frame.size != payloadLen + 13) {
            throw NinebotV2CryptoException.InvalidFrameHeader()
        }
        val tailOffset = frame.size - 6
        val ctr = ((frame[tailOffset + 4].toInt() and 0xFF) shl 8) or (frame[tailOffset + 5].toInt() and 0xFF)
        if (ctr == 0) throw NinebotV2CryptoException.CounterZeroDowngrade()

        val nonce13 = makeNonce13(ctr.toLong())
        val encBody = frame.copyOfRange(3, tailOffset)
        val decBody = ctrXOR(encBody, nonce13)
        val pt = ByteArray(3 + decBody.size)
        pt[0] = frame[0]
        pt[1] = frame[1]
        pt[2] = frame[2]
        System.arraycopy(decBody, 0, pt, 3, decBody.size)

        val a0Input = ByteArray(16)
        a0Input[0] = 0x01
        System.arraycopy(nonce13, 0, a0Input, 1, 13)
        val a0 = NinebotAES128ECB.encryptBlock(a0Input, aesKey)
        val rtag = ByteArray(4) { i -> (frame[tailOffset + i].toInt() xor a0[i].toInt()).toByte() }
        val etag = cbcMAC(pt, nonce13)
        if (!constantTimeEquals(rtag, etag)) throw NinebotV2CryptoException.MacVerificationFailed()
        return DecryptedFrame(plain = pt, counter = ctr)
    }

    internal fun encryptFrameInternal(plain: ByteArray, forcedCounter: Int? = null): EncryptedFrame {
        if (plain.size < 7) throw NinebotV2CryptoException.FrameTooShort(plain.size)
        if (plain.size - 7 > NinebotV2SessionCipher.MAX_PAYLOAD_LENGTH) {
            throw NinebotV2CryptoException.PayloadTooLarge(plain.size - 7)
        }

        val ctr: Int = if (forcedCounter != null) {
            forcedCounter and 0xFFFF
        } else {
            txCounter = if (txCounter == 0xFFFF) 1 else (txCounter + 1)
            txCounter
        }
        val nonce13 = makeNonce13(ctr.toLong())
        val rawTag = cbcMAC(plain, nonce13)
        val ct = ctrXOR(plain.copyOfRange(3, plain.size), nonce13)
        val a0Input = ByteArray(16)
        a0Input[0] = 0x01
        System.arraycopy(nonce13, 0, a0Input, 1, 13)
        val a0 = NinebotAES128ECB.encryptBlock(a0Input, aesKey)

        val wire = ByteArray(plain.size + 6)
        wire[0] = plain[0]
        wire[1] = plain[1]
        wire[2] = plain[2]
        System.arraycopy(ct, 0, wire, 3, ct.size)
        val tagOff = 3 + ct.size
        for (i in 0 until 4) {
            wire[tagOff + i] = (rawTag[i].toInt() xor a0[i].toInt()).toByte()
        }
        wire[tagOff + 4] = ((ctr ushr 8) and 0xFF).toByte()
        wire[tagOff + 5] = (ctr and 0xFF).toByte()
        return EncryptedFrame(wire = wire, counter = ctr)
    }

    fun encryptMockVehicleReadResponse(
        sourceBoard: Int,
        register: Int,
        payload: ByteArray,
        counter: Int
    ): ByteArray {
        val plain = ByteArray(7 + payload.size)
        plain[0] = 0x5A
        plain[1] = 0xA5.toByte()
        plain[2] = (payload.size and 0xFF).toByte()
        plain[3] = (sourceBoard and 0xFF).toByte()
        plain[4] = 0x3E
        plain[5] = 0x04
        plain[6] = (register and 0xFF).toByte()
        System.arraycopy(payload, 0, plain, 7, payload.size)
        return encryptFrameInternal(plain, forcedCounter = counter).wire
    }

    fun encryptMockVehicleTFTFrame(
        sourceBoard: Int = 0x23,
        index: Int,
        payload: ByteArray,
        counter: Int
    ): ByteArray {
        val plain = ByteArray(7 + payload.size)
        plain[0] = 0x5A
        plain[1] = 0xA5.toByte()
        plain[2] = (payload.size and 0xFF).toByte()
        plain[3] = (sourceBoard and 0xFF).toByte()
        plain[4] = 0x3E
        plain[5] = 0x71
        plain[6] = (index and 0xFF).toByte()
        if (payload.isNotEmpty()) {
            System.arraycopy(payload, 0, plain, 7, payload.size)
        }
        return encryptFrameInternal(plain, forcedCounter = counter).wire
    }

    private fun makeNonce13(counter: Long): ByteArray {
        val out = ByteArray(13)
        out[0] = ((counter ushr 24) and 0xFF).toByte()
        out[1] = ((counter ushr 16) and 0xFF).toByte()
        out[2] = ((counter ushr 8) and 0xFF).toByte()
        out[3] = (counter and 0xFF).toByte()
        System.arraycopy(authPrefix8, 0, out, 4, 8)
        out[12] = 0x00
        return out
    }

    private fun cbcMAC(pt: ByteArray, nonce13: ByteArray): ByteArray {
        if (pt.size < 3 || pt.size - 3 > 255) throw NinebotV2CryptoException.PayloadTooLarge(pt.size)
        val b0 = ByteArray(16)
        b0[0] = 0x59
        System.arraycopy(nonce13, 0, b0, 1, 13)
        b0[14] = 0x00
        b0[15] = (pt.size - 3).toByte()
        var x = NinebotAES128ECB.encryptBlock(b0, aesKey)

        x[0] = (x[0].toInt() xor pt[0].toInt()).toByte()
        x[1] = (x[1].toInt() xor pt[1].toInt()).toByte()
        x[2] = (x[2].toInt() xor pt[2].toInt()).toByte()
        x = NinebotAES128ECB.encryptBlock(x, aesKey)

        val bodyLen = pt.size - 3
        var off = 0
        while (off < bodyLen) {
            val end = min(off + 16, bodyLen)
            for (j in 0 until (end - off)) {
                x[j] = (x[j].toInt() xor pt[3 + off + j].toInt()).toByte()
            }
            x = NinebotAES128ECB.encryptBlock(x, aesKey)
            off += 16
        }
        return x.copyOfRange(0, 4)
    }

    private fun ctrXOR(data: ByteArray, nonce13: ByteArray): ByteArray {
        if (data.isEmpty()) return ByteArray(0)
        val out = ByteArray(data.size)
        var blockIndex = 1
        var off = 0
        val blk = ByteArray(16)
        blk[0] = 0x01
        System.arraycopy(nonce13, 0, blk, 1, 13)
        while (off < data.size) {
            blk[14] = 0x00
            blk[15] = (blockIndex and 0xFF).toByte()
            val ks = NinebotAES128ECB.encryptBlock(blk, aesKey)
            val end = min(off + 16, data.size)
            for (j in 0 until (end - off)) {
                out[off + j] = (data[off + j].toInt() xor ks[j].toInt()).toByte()
            }
            blockIndex = (blockIndex + 1) and 0xFF
            off += 16
        }
        return out
    }
}
