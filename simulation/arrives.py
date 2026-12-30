"""arrives <tcp|udp> <address> <port>

Succeeds when the address answers on the port or refuses it. A firewall that drops does neither, and nor does a UDP
service that stays silent, so for UDP only a failure here proves anything.
"""

import socket
import sys

proto, address, port = sys.argv[1], sys.argv[2], int(sys.argv[3])
sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM if proto == "tcp" else socket.SOCK_DGRAM)
sock.settimeout(1)
try:
    sock.connect((address, port))
    if proto == "udp":
        sock.send(b"knock")
        sock.recv(1)
except ConnectionRefusedError:
    pass
except TimeoutError:
    sys.exit(1)
