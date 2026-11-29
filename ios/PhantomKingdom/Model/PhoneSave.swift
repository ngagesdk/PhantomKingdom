/*
 * The N-Gage's own save.dat: Blowfish (ECB) with the phone's IMEI and a
 * four-byte salt (101fd3dd.ini) as key, the salt appended in the app's
 * format. The same as the Android app's PhoneSave.
 *
 * SPDX-License-Identifier: MIT
 */
import CommonCrypto
import Foundation

enum PhoneSave {
    static let encryptedSize = 0x295c
    static let phoneFileSize = encryptedSize - 4
    private static let plainSize = phoneFileSize

    static func isPhoneSave(_ data: Data) -> Bool { data.count == encryptedSize }

    static func joinPhoneFiles(_ save: Data, _ salt: Data) throws -> Data {
        if save.count != phoneFileSize { throw SaveError("Invalid N-Gage save size.") }
        if salt.count != 4 { throw SaveError("The N-Gage salt file must be exactly 4 bytes.") }
        return save + salt
    }

    static func requirePhoneSave(_ data: Data) throws {
        if !isPhoneSave(data) {
            throw SaveError("Unsupported save size: \(data.count) bytes. Expected \(encryptedSize) bytes for an encrypted N-Gage save. The save may use a different format or be incomplete.")
        }
    }

    /** The phone keeps 32-bit words big-endian for its Blowfish: reverse each word around the cipher. */
    private static func reverseWords(_ data: inout [UInt8]) {
        var i = 0
        while i + 3 < data.count {
            data.swapAt(i, i + 3)
            data.swapAt(i + 1, i + 2)
            i += 4
        }
    }

    private static func crypt(_ data: Data, imei: String, salt: Data, encrypt: Bool) throws -> Data {
        var words = [UInt8](data)
        reverseWords(&words)
        let key = [UInt8](Data(imei.utf8) + salt)
        let outCount = words.count + kCCBlockSizeBlowfish
        var out = [UInt8](repeating: 0, count: outCount)
        var moved = 0
        let status = CCCrypt(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt), CCAlgorithm(kCCAlgorithmBlowfish),
                             CCOptions(kCCOptionECBMode), key, key.count, nil,
                             words, words.count, &out, outCount, &moved)
        guard status == CCCryptorStatus(kCCSuccess), moved == words.count else {
            throw SaveError("N-Gage save encryption is unavailable on this device.")
        }
        var result = Array(out.prefix(moved))
        reverseWords(&result)
        return Data(result)
    }

    static func decrypt(_ data: Data, imei: String) throws -> Data {
        try requirePhoneSave(data)
        let identity = Data("imei=\(imei)\n".utf8)
        try SaveArchive.validate(data, identity)
        let plain = try crypt(data.prefix(plainSize), imei: imei, salt: data.suffix(4), encrypt: false)
        do {
            try SaveArchive.validate(plain, identity)
        } catch {
            throw SaveError("The IMEI does not match the save, or the save is damaged.")
        }
        return plain
    }

    static func validate(_ data: Data, imei: String) throws -> SaveArchive {
        _ = try decrypt(data, imei: imei)
        return SaveArchive(save: data, identity: Data("imei=\(imei)\n".utf8))
    }

    static func encrypt(_ plain: Data, imei: String, salt: Data) throws -> Data {
        if salt.count != 4 { throw SaveError("Invalid N-Gage save salt.") }
        let identity = Data("imei=\(imei)\n".utf8)
        if plain.count != plainSize { throw SaveError("Invalid unencrypted save size.") }
        try SaveArchive.validate(plain, identity)
        return try crypt(plain, imei: imei, salt: salt, encrypt: true) + salt
    }
}
