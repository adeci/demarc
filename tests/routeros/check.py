#!/usr/bin/env python3
"""Checks RouterOS scripts for what leaves a blank device unreachable, half configured, open or holding a secret.

With --mutations it also breaks the scripts in each way MUTATIONS lists, and passes only if every broken script is
rejected for that reason.
"""

import argparse
import re
import sys
from pathlib import Path

LIMIT = 65536
QUOTED = r'"(?:[^"\\]|\\.)*"'
VALUE = rf"\$?{QUOTED}|[^\s\"\]]+"
COMMAND = re.compile(rf"(/[a-z0-9 -]+?) (add|set)(?: \[find ([a-z-]+)=({QUOTED})\])?((?: [a-z0-9.-]+=(?:{VALUE}))*)$")
ARGUMENT = re.compile(rf" ([a-z0-9.-]+)=({VALUE})")
GUARD = re.compile(rf":if \(\[:len \$({QUOTED})\] = 0\) do=\{{ :error {QUOTED} \}}$")
WAIT = re.compile(r"\{ :local waited 0; :while ")
VARIABLE = re.compile(rf"(?<!\\)\$({QUOTED})")
# The menus whose entries a setting of the same name refers to; every other reference is to an interface.
PROFILES = {
    "/interface wifi security": "security",
    "/interface wifi datapath": "datapath",
    "/interface wifi configuration": "configuration",
    "/user group": "group",
    "/ip dhcp-client option": "dhcp-options",
    "/interface list": "list",
    "/ip pool": "address-pool",
    "/ip dhcp-server": "server",
}
INTERFACES = {"bridge", "interface", "master-interface", "tagged", "untagged", "in-interface", "out-interface"}
MANAGEMENT = {"/system identity", "/user", "/ip dhcp-client option"}


def text(value: str) -> str:
    return re.sub(r"\\(.)", r"\1", value[1:-1]) if value.startswith('"') else value


def problems(script: str) -> list[str]:
    found = []
    if len(script.encode()) >= LIMIT:
        found.append(f"is {len(script.encode())} bytes; RouterOS runs no script of 64 KiB or more")
    guarded, made, commands, waits = set(), {}, [], False
    # A blank device has one account, with full rights and no password.
    users = {"admin": {"group": '"full"'}}
    for number, line in enumerate(script.splitlines(), 1):
        if not line or line.startswith("#"):
            continue
        guard = GUARD.match(line)
        for variable in map(text, VARIABLE.findall(line)):
            if not guard and variable not in guarded:
                found.append(f"line {number}: uses the variable {variable} before checking it is set")
        if line.startswith((":", "{")):
            if commands:
                found.append(f"line {number}: a script line after the first command")
            elif guard:
                guarded.add(text(guard[1]))
            elif line.count("{") != line.count("}") or line.replace('\\"', "").count('"') % 2:
                found.append(f"line {number}: unbalanced")
            waits = waits or bool(WAIT.match(line))
            continue
        if not commands and not waits:
            found.append(f"line {number}: configures before waiting for the interfaces, which can appear late")
        match = COMMAND.match(line)
        if not match:
            found.append(f"line {number}: not a command: {line}")
            continue
        menu, verb, key, row, rest = match.groups()
        arguments = dict(ARGUMENT.findall(rest))
        commands.append((number, menu, verb, arguments))
        name = text(arguments["name"]) if verb == "add" and "name" in arguments else key and text(row)
        if name and key in (None, "name", "default-name"):
            made.setdefault((PROFILES.get(menu, "interface" if menu.startswith("/interface") else menu), name), number)
        if menu == "/user":
            user = users.setdefault(name, {}) if verb == "add" else users.get(name)
            if user is None:
                found.append(f"line {number}: sets the user {name}, which a blank device does not have")
            else:
                user.update(arguments)
        for setting in ("password", "passphrase", "security.passphrase"):
            if not arguments.get(setting, "$").startswith("$"):
                found.append(f"line {number}: the value of {setting} is in the script")

    for number, menu, verb, arguments in commands:
        for setting, value in arguments.items():
            kind = "interface" if setting in INTERFACES else setting
            for name in text(value).split(","):
                if made.get((kind, name), 0) > number:
                    found.append(f"line {number}: uses {name} before line {made[kind, name]} makes it")

    found += [f"leaves the user {name} without a password" for name, user in users.items() if "password" not in user]
    if not any(user.get("group") == '"full"' and user.get("disabled") != "yes" for user in users.values()):
        found.append("leaves no user with full rights enabled, so no one can administer it")

    found += routing(commands) if any(menu == "/ip address" for _, menu, _, _ in commands) else managed(commands)

    filtering = [i for i, (*_, arguments) in enumerate(commands) if arguments.get("vlan-filtering") == "yes"]
    for i in filtering:
        if commands[i][2] == "add":
            found.append(f"line {commands[i][0]}: makes a bridge that filters VLANs before its ports and VLANs exist")
    if filtering and filtering != list(range(filtering[0], len(commands))):
        found.append(f"line {commands[filtering[0]][0]}: turns VLAN filtering on before the last command")
    return found


def managed(commands: list) -> list[str]:
    """What keeps the router from managing an appliance while its script runs."""
    clients = [i for i, (_, menu, verb, _) in enumerate(commands) if (menu, verb) == ("/ip dhcp-client", "add")]
    if not clients:
        return ["adds no DHCP client, so the router never reaches it"]
    return [
        f"line {number}: {menu} comes before the DHCP client that brings management back"
        for number, menu, _, _ in commands[: clients[0]]
        if menu not in MANAGEMENT
    ]


def routing(commands: list) -> list[str]:
    """What has a router serve a network before it is on it, shut its admin networks out, or let the internet in."""
    found, addressed, closed, ssh = [], set(), {}, False
    for number, menu, verb, arguments in commands:
        if menu == "/ip address":
            addressed.add(text(arguments["interface"]))
        elif menu == "/ip dhcp-server" and text(arguments["interface"]) not in addressed:
            found.append(f"line {number}: serves DHCP on {text(arguments['interface'])} before it has an address")
        elif menu == "/ip firewall filter":
            chain, action = text(arguments["chain"]), text(arguments["action"])
            if chain in closed:
                found.append(f"line {number}: adds to {chain} after line {closed[chain]} drops everything")
            elif action == "drop" and set(arguments) <= {"action", "chain", "comment"}:
                closed[chain] = number
            if (chain, action) == ("input", "accept") and "22" in text(arguments.get("dst-port", "")).split(","):
                ssh = True
        elif (menu, verb) == ("/ip dhcp-client", "add") and "input" not in closed:
            found.append(f"line {number}: takes an uplink before the input chain drops what it does not accept")
    if not ssh:
        found.append("lets no one ssh in, which locks out its admin networks")
    return found


def moved(line: str, before: str):
    """The first line matching line, moved in front of the first matching before."""

    def mutate(script: str) -> str | None:
        lines = script.splitlines(keepends=True)
        source = next((i for i, text in enumerate(lines) if re.search(line, text)), None)
        target = next((i for i, text in enumerate(lines) if re.search(before, text)), None)
        if source is None or target is None:
            return None
        lines.insert(target - (source < target), lines.pop(source))
        return "".join(lines)

    return mutate


def replaced(old: str, new: str):
    return lambda script: script.replace(old, new, 1) if old in script else None


def rewritten(pattern: str, new: str):
    """The first match of pattern in a line, replaced."""

    def mutate(script: str) -> str | None:
        broken = re.sub(pattern, new, script, count=1, flags=re.MULTILINE)
        return None if broken == script else broken

    return mutate


# How a script can break, each with what the check must say about it.
MUTATIONS = {
    "grows past 64 KiB": ("64 KiB", lambda script: script + ("#" * 99 + "\n") * 700),
    "leaves a quote open": ("not a command", replaced('identity set name="', 'identity set name=""')),
    "holds a password": ("is in the script", replaced('password=$"', 'password="')),
    "leaves admin open": ("admin without a password", rewritten(r"^(/user set .*) password=\S+", r"\1")),
    "sets a user it never adds": ("does not have", rewritten(r"^/user add (.*) (name=\S+)", r"/user set [find \2] \1")),
    "adds a user without rights": ("no user with full rights", replaced('add group="full"', 'add group="read"')),
    "skips a check": ("before checking it is set", lambda script: re.sub(r"(?m)^:if .*\n", "", script, count=1)),
    "does not wait": ("before waiting", lambda script: re.sub(r"(?m)^\{ :local waited.*\n", "", script)),
    "adds the DHCP client late": ("before the DHCP client", moved(r"^/ip dhcp-client add dhcp", r"^/ip neighbor")),
    "filters VLANs early": ("on before the last command", moved("vlan-filtering=yes", r"^/interface bridge port add")),
    "makes a bridge filtering": ("filters VLANs before", replaced("vlan-filtering=no", "vlan-filtering=yes")),
    "bridges a VLAN interface first": ("before line", moved(r'^/interface bridge port .*-v\d+"', r"^/interface vlan")),
    "adds a virtual interface first": ("before line", moved(r"^/interface wifi add", r"^/interface wifi set")),
    "configures before its datapath": ("before line", moved(r"^/interface wifi config", r"^/interface wifi datap")),
    "adds a user before its group": ("before line", moved(r"^/user add", r"^/user group add")),
    "serves DHCP before its address": ("before it has an address", moved(r"^/ip dhcp-server add", r"^/ip address add")),
    "drops before it accepts": ("drops everything", moved(r'"input_drop_default"', r'"input_accept_admin"')),
    "locks out the admin networks": ("locks out", replaced('dst-port="22,8728"', 'dst-port="8728"')),
    "takes an uplink first": ("takes an uplink before", moved(r"^/ip dhcp-client add check", r"^/ip firewall filter")),
}

parser = argparse.ArgumentParser()
parser.add_argument("scripts", nargs="+", type=Path)
parser.add_argument("--mutations", action="store_true", help="also break the scripts, and expect each caught")
args = parser.parse_args()
scripts = {path.name: path.read_text() for path in args.scripts}
failed = [f"{name}: {problem}" for name, script in scripts.items() for problem in problems(script)]
for way, (expected, mutate) in MUTATIONS.items() if args.mutations else ():
    broken = {name: mutate(script) for name, script in scripts.items()}
    if not any(broken.values()):
        failed.append(f"no script breaks so that it {way}")
    for name, script in broken.items():
        if script is not None:
            caught = [problem for problem in problems(script) if expected in problem]
            print(f"{name}, which {way}: {caught[0] if caught else 'not caught'}")
            failed += [] if caught else [f"{name} {way}, and the check did not say so"]
print("\n".join(failed) or f"{len(scripts)} scripts as they should be")
sys.exit(bool(failed))
