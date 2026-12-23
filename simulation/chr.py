# RouterOS CHR, MikroTik's build for x86 VMs, run by QEMU beside a test's VMs from a copy of its image whose first boot
# runs a script. Each CHR is known by its name; CHR holds the image and the tools.
import base64
import json
import os
import shutil
import socket
import struct
import subprocess
import time


def chr_disk(name: str, script: str) -> str:
    """A copy of the image that runs script once on its first boot: RouterOS's /rw/autorun.scr, on partition 2."""
    path = f"{os.environ['TMPDIR']}/{name}.img"
    shutil.copyfile(CHR["image"], path)
    os.chmod(path, 0o644)
    with open(path, "rb") as image:
        (sector,) = struct.unpack_from("<I", image.read(512), 0x1BE + 16 + 8)
    partition = f"{path}?offset={sector * 512}"
    with open(f"{path}.scr", "w") as file:
        file.write(script)
    for request in ("rm /rw/autorun.scr", f"write {path}.scr /rw/autorun.scr", "cat /rw/autorun.scr"):
        written = subprocess.run([CHR["debugfs"], "-w", "-R", request, partition], check=True, capture_output=True)
    assert written.stdout == script.encode(), f"{name}: the script is not on its disk"
    return path


def chr_boot(name: str, script: str, nics: list[dict]) -> subprocess.Popen:
    """Boots CHR from blank with a NIC for each of nics, { mac, netdev }, and QEMU's guest agent."""
    command = [CHR["qemu"], "-name", name, "-machine", "pc,accel=kvm", "-cpu", "host", "-m", str(256 + 8 * len(nics))]
    command += ["-nodefaults", "-display", "none", "-serial", f"file:{os.environ['out']}/{name}.console"]
    command += ["-drive", f"file={chr_disk(name, script)},format=raw,if=none,id=disk"]
    command += ["-device", "virtio-blk-pci,drive=disk,addr=0x02", "-device", "virtio-serial-pci,id=serial,addr=0x03"]
    command += ["-chardev", f"socket,id=agent,path={os.environ['TMPDIR']}/{name}.agent,server=on,wait=off"]
    command += ["-device", "virtserialport,bus=serial.0,chardev=agent,name=org.qemu.guest_agent.0"]
    for index, nic in enumerate(nics):
        # RouterOS names NICs in PCI order. With MSI-X, RouterOS on one CPU loses the 27th.
        device = f"virtio-net-pci,netdev=nic{index},mac={nic['mac']},addr={index + 4:#04x},vectors=0"
        command += ["-netdev", f"{nic['netdev']},id=nic{index}", "-device", device]
    return subprocess.Popen(command)


def chr_agent(name: str, command: str, **arguments):
    """What the guest agent answers to command."""
    with socket.socket(socket.AF_UNIX) as connection:
        connection.settimeout(5)
        connection.connect(f"{os.environ['TMPDIR']}/{name}.agent")
        stream = connection.makefile("rwb")

        def call(command: str, **arguments):
            stream.write(json.dumps({"execute": command, "arguments": arguments}).encode() + b"\n")
            stream.flush()
            while True:
                line = stream.readline()
                if not line:
                    raise ConnectionError(f"{name}: its guest agent hung up")
                reply = json.loads(line.strip(b"\xff \r\n") or b"{}")
                if "error" in reply:
                    raise RuntimeError(f"{name}: {command}: {reply['error']}")
                if "return" in reply:
                    return reply["return"]

        # A fresh id skips an answer an earlier connection left unread.
        nonce = int.from_bytes(os.urandom(3), "big")
        while call("guest-sync", id=nonce) != nonce:
            pass
        return call(command, **arguments)


def chr_run(name: str, script: str) -> str:
    """What a RouterOS script prints."""
    data = base64.b64encode(script.encode()).decode()
    pid = chr_agent(name, "guest-exec", **{"input-data": data, "capture-output": True})["pid"]
    while not (status := chr_agent(name, "guest-exec-status", pid=pid))["exited"]:
        time.sleep(0.1)
    return base64.b64decode(status.get("out-data", "")).decode(errors="replace")


def chr_configured(name: str) -> None:
    """Waits until CHR has run its script to the end, which leaves a line in its log."""
    deadline = time.monotonic() + 240
    while time.monotonic() < deadline:
        try:
            if chr_run(name, ':put [:len [/log find where message="demarc: configured"]]').strip() == "1":
                return
        except (OSError, RuntimeError):
            pass
        time.sleep(1)
    raise Exception(f"{name} did not run its script to the end:\n{chr_run(name, '/log print')}")
