import unittest

from select_ios_simulator import select_simulator


IOS = "com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19"
OLDER_IOS = "com.apple.CoreSimulator.SimRuntime.iOS-26-5"
WATCH_OS = "com.apple.CoreSimulator.SimRuntime.watchOS-27-2"
IPHONE = "com.apple.CoreSimulator.SimDeviceType.iPhone-19"
IPAD = "com.apple.CoreSimulator.SimDeviceType.iPad-Pro"
PHONE_1 = "9F962C01-684A-4CC1-8823-A88791A550B3"
PHONE_2 = "880472E0-37FF-41BA-B89A-E9EC24F485A0"


def device(udid, *, type_id=IPHONE, state="Shutdown", available=True):
    return {
        "deviceTypeIdentifier": type_id,
        "udid": udid,
        "state": state,
        "isAvailable": available,
        # A renamed simulator must still be recognized as an iPhone.
        "name": "Hello TukTuk test device",
    }


def inventory(devices):
    return {
        "devices": devices,
        "runtimes": [
            {"identifier": name, "version": version, "isAvailable": True}
            for name, version in [(IOS, "27.2"), (OLDER_IOS, "26.5"), (WATCH_OS, "27.2")]
        ],
        "devicetypes": [
            {"identifier": IPHONE, "productFamily": "iPhone"},
            {"identifier": IPAD, "productFamily": "iPad"},
        ],
    }


class SelectSimulatorTest(unittest.TestCase):
    def test_suffixed_runtime_uses_version_and_canonical_device_udid(self):
        data = inventory(
            {OLDER_IOS: [device(PHONE_2, state="Booted")], IOS: [device(PHONE_1.lower())]}
        )
        self.assertEqual(select_simulator(data, "27.2"), (PHONE_1, "Shutdown", IOS))

    def test_prefers_booted_device_on_matching_runtime(self):
        data = inventory({IOS: [device(PHONE_1), device(PHONE_2, state="Booted")]})
        self.assertEqual(select_simulator(data, "27.2"), (PHONE_2, "Booted", IOS))

    def test_falls_back_to_available_ios_if_sdk_has_no_matching_runtime(self):
        data = inventory({OLDER_IOS: [device(PHONE_1)]})
        self.assertEqual(select_simulator(data, "27.2"), (PHONE_1, "Shutdown", OLDER_IOS))

    def test_filters_unavailable_devices_and_runtimes_wrong_family_and_invalid_id(self):
        data = inventory(
            {
                IOS: [device(PHONE_1)],
                WATCH_OS: [device(PHONE_2)],
                OLDER_IOS: [
                    device(PHONE_2, available=False),
                    device(PHONE_2, type_id=IPAD),
                    device("not-a-udid"),
                    device(None),
                ],
            }
        )
        data["runtimes"][0]["isAvailable"] = False
        with self.assertRaisesRegex(ValueError, "No available iPhone simulator"):
            select_simulator(data, "27.2")


if __name__ == "__main__":
    unittest.main()
