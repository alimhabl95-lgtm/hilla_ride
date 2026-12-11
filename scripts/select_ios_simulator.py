"""Select an available iPhone from `xcrun simctl list -j`."""

import argparse
import json
import sys
from uuid import UUID


def select_simulator(inventory, sdk_version):
    runtimes = {
        runtime["identifier"]: runtime
        for runtime in inventory["runtimes"]
        if runtime.get("isAvailable") is True
        and runtime["identifier"].startswith("com.apple.CoreSimulator.SimRuntime.iOS-")
    }
    families = {
        device_type["identifier"]: device_type.get("productFamily")
        for device_type in inventory["devicetypes"]
    }

    candidates = []
    for runtime_id, devices in inventory["devices"].items():
        runtime = runtimes.get(runtime_id)
        if runtime is None:
            continue
        for device in devices:
            state = device.get("state")
            if device.get("isAvailable") is not True or state not in {"Booted", "Shutdown"}:
                continue
            type_id = device.get("deviceTypeIdentifier", "")
            family = families.get(type_id)
            if family != "iPhone" and not (
                family is None
                and type_id.startswith("com.apple.CoreSimulator.SimDeviceType.iPhone-")
            ):
                continue
            raw_udid = device.get("udid")
            if not isinstance(raw_udid, str):
                continue
            try:
                udid = str(UUID(raw_udid)).upper()
            except ValueError:
                continue

            # Runtime identifiers can contain model suffixes (e.g. iPhone19).
            # Match the SDK using the runtime's version field, not its identifier.
            rank = (runtime.get("version") == sdk_version, state == "Booted")
            candidates.append((rank, (udid, state, runtime_id)))

    if not candidates:
        raise ValueError("No available iPhone simulator with a valid UDID")
    return max(candidates, key=lambda candidate: candidate[0])[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sdk-version", required=True)
    args = parser.parse_args()
    try:
        simulator = select_simulator(json.load(sys.stdin), args.sdk_version)
    except (ValueError, KeyError) as error:
        sys.exit(f"iOS simulator selection failed: {error}")
    print(*simulator, sep="\t")


if __name__ == "__main__":
    main()
