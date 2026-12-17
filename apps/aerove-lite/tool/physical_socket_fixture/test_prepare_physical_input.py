import base64
import json
import unittest
import uuid

from prepare_physical_input import prepare, BASELINE_SIGNER

SPEC = dict(source="a"*40, tree="b"*40, apkSha256="1"*64, apkSignerSha256="2"*64,
            runnerApkSha256="3"*64, fixtureApkSha256="4"*64, fixtureSignerSha256="5"*64,
            profileSourceSha256="6"*64, deviceSerial="LAB123", bootId=str(uuid.UUID(int=9)),
            host="192.168.1.2", phone="192.168.1.3", port=24556)


class InputTests(unittest.TestCase):
    def test_exact_round_trip_and_separation(self):
        seed = iter(uuid.UUID(int=i) for i in range(11, 15))
        result = prepare(SPEC, new_uuid=lambda: next(seed))
        args = result["arguments"]
        encoded = args["physicalRunB64"]
        self.assertNotIn("=", encoded)
        payload = json.loads(base64.urlsafe_b64decode(encoded + "=" * (-len(encoded) % 4)))
        self.assertEqual({k: payload[k] for k in SPEC}, SPEC)
        self.assertEqual(payload["nonces"], [str(uuid.UUID(int=i)) for i in range(12, 15)])
        self.assertEqual(args["apkSha256"], payload["apkSha256"])
        self.assertFalse(result["deviceValidated"])
        self.assertFalse(result["releaseAccepted"])

    def test_refuses_emulator_and_nonlab_endpoints(self):
        for wrong in (dict(host="10.0.2.2"), dict(host="100.64.0.1"), dict(host="127.0.0.1"),
                      dict(host="192.168.000.2"), dict(phone=SPEC["host"]), dict(deviceSerial="emulator-5554")):
            with self.subTest(wrong=wrong), self.assertRaises(ValueError):
                prepare(SPEC | wrong)

    def test_refuses_unsafe_signer_and_duplicate_package_identity(self):
        with self.assertRaises(ValueError):
            prepare(SPEC | dict(apkSignerSha256=BASELINE_SIGNER))
        with self.assertRaises(ValueError):
            prepare(SPEC | dict(runnerApkSha256=SPEC["apkSha256"]))

    def test_refuses_type_coercion_and_reused_challenges(self):
        for wrong in (dict(port=True), dict(port="80"), dict(port=65536), dict(unexpected=True)):
            with self.subTest(wrong=wrong), self.assertRaises(ValueError):
                prepare(SPEC | wrong)
        with self.assertRaises(ValueError):
            prepare(SPEC, new_uuid=lambda: uuid.UUID(int=10))


if __name__ == "__main__":
    unittest.main()
