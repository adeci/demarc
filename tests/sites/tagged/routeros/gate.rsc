# gate, a C52iG-5HaxD2HaxD: its whole configuration, for a device with none.
:if ([:len $"routeros-admin"] = 0) do={ :error "gate: the variable routeros-admin is not set" }
:if ([:len $"wifi-guest"] = 0) do={ :error "gate: the variable wifi-guest is not set" }
:if ([:len $"wifi-home"] = 0) do={ :error "gate: the variable wifi-home is not set" }
{ :local waited 0; :while (([:len [/interface ethernet find]] < 5) || ([:len [/interface wifi find]] < 2)) do={ :if ($waited = 60) do={ :error "gate: its interfaces did not appear" }; :delay 1s; :set waited ($waited + 1) } }
/system identity set name="gate"
/user set [find name="admin"] password=$"routeros-admin"
/ip service set [find name="ssh"] address="10.10.0.0/24" port=22
/ip service set [find name="api"] address="10.10.0.0/24" port=8728
/system clock set time-zone-autodetect=no
/system ntp client set enabled=yes servers="pool.ntp.org"
/ipv6 settings set disable-ipv6=yes
/ip service set [find name="api-ssl"] disabled=yes port=8729
/ip service set [find name="ftp"] disabled=yes port=21
/ip service set [find name="telnet"] disabled=yes port=23
/ip service set [find name="winbox"] disabled=yes port=8291
/ip service set [find name="www"] disabled=yes port=80
/tool mac-server set allowed-interface-list="none"
/tool mac-server mac-winbox set allowed-interface-list="none"
/tool mac-server ping set enabled=no
/tool bandwidth-server set enabled=no
/ip neighbor discovery-settings set discover-interface-list="none"
/interface bridge add name="bridge" vlan-filtering=no
/interface bridge port add bridge="bridge" frame-types="admit-only-vlan-tagged" ingress-filtering=yes interface="ether2"
/interface bridge port add bridge="bridge" comment="nas" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether3" pvid=10
/interface bridge port add bridge="bridge" comment="printer" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether4" pvid=20
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether5" pvid=30
/interface bridge vlan add bridge="bridge" tagged="bridge,ether2" untagged="ether3" vlan-ids="10"
/interface bridge vlan add bridge="bridge" tagged="bridge,ether2" untagged="ether4" vlan-ids="20"
/interface bridge vlan add bridge="bridge" tagged="bridge,ether2" untagged="ether5" vlan-ids="30"
/interface vlan add interface="bridge" name="vlan30" vlan-id=30
/interface vlan add interface="bridge" name="vlan10" vlan-id=10
/interface vlan add interface="bridge" name="vlan20" vlan-id=20
/ip address add address="10.30.0.1/24" interface="vlan30"
/ip address add address="10.10.0.1/24" interface="vlan10"
/ip address add address="10.20.0.1/24" interface="vlan20"
/ip pool add name="guest" ranges="10.30.0.100-10.30.0.250"
/ip dhcp-server add address-pool="guest" interface="vlan30" name="guest"
/ip dhcp-server network add address="10.30.0.0/24" dns-server="10.30.0.1" domain="home.arpa" gateway="10.30.0.1"
/ip pool add name="home" ranges="10.10.0.100-10.10.0.250"
/ip dhcp-server add address-pool="home" interface="vlan10" name="home"
/ip dhcp-server network add address="10.10.0.0/24" dns-server="10.10.0.1" domain="home.arpa" gateway="10.10.0.1"
/ip pool add name="things" ranges="10.20.0.100-10.20.0.250"
/ip dhcp-server add address-pool="things" interface="vlan20" name="things"
/ip dhcp-server network add address="10.20.0.0/24" dns-server="10.20.0.1" domain="home.arpa" gateway="10.20.0.1"
/ip dhcp-server lease add address="10.10.0.10" client-id="01:02:03:04:05:06:07" comment="nas" mac-address="52:54:00:20:00:01" server="home"
/ip dhcp-server lease add address="10.20.0.20" comment="printer" mac-address="52:54:00:20:00:02" server="things"
/ip dns set allow-remote-requests=yes
/ip dns static add address="10.10.0.1" name="gate.home.arpa" type="A"
/ip dns static add address="10.10.0.10" name="nas.home.arpa" type="A"
/ip dns static add address="10.20.0.20" name="printer.home.arpa" type="A"
/ip dns static add address="10.10.0.10" regexp="^wiki\\.example\\.org\$" type="A"
/system ntp server set enabled=yes
/interface list add name="admin"
/interface list member add interface="vlan10" list="admin"
/interface list add name="lan"
/interface list member add interface="vlan30" list="lan"
/interface list member add interface="vlan10" list="lan"
/interface list member add interface="vlan20" list="lan"
/interface list add name="time"
/interface list member add interface="vlan10" list="time"
/interface list add name="wan"
/interface list member add interface="ether1" list="wan"
/ip firewall filter add action="accept" chain="input" comment="input_accept_established_related" connection-state="established,related"
/ip firewall filter add action="drop" chain="input" comment="input_drop_invalid" connection-state="invalid"
/ip firewall filter add action="accept" chain="input" comment="input_accept_loopback" in-interface="lo"
/ip firewall filter add action="accept" chain="input" comment="input_accept_icmp" protocol="icmp"
/ip firewall filter add action="accept" chain="input" comment="input_accept_dhcp_dns" dst-port="53,67" in-interface-list="lan" protocol="udp"
/ip firewall filter add action="accept" chain="input" comment="input_accept_dns_tcp" dst-port="53" in-interface-list="lan" protocol="tcp"
/ip firewall filter add action="accept" chain="input" comment="input_accept_ntp" dst-port="123" in-interface-list="time" protocol="udp"
/ip firewall filter add action="accept" chain="input" comment="input_accept_admin" dst-port="22,8728" in-interface-list="admin" protocol="tcp"
/ip firewall filter add action="accept" chain="input" comment="input_accept_home_to_router_tcp" dst-port="8291" in-interface="vlan10" protocol="tcp"
/ip firewall filter add action="accept" chain="input" comment="input_accept_open_udp" dst-port="13231" in-interface-list="wan" protocol="udp"
/ip firewall filter add action="drop" chain="input" comment="input_drop_broadcast" dst-address-type="broadcast,multicast"
/ip firewall filter add action="drop" chain="input" comment="input_drop_chatter" dst-port="1900,5351,5678,15252,21027,27036" protocol="udp"
/ip firewall filter add action="log" chain="input" comment="input_log" limit="6/1m,12:packet" log-prefix="gate-fw input-drop"
/ip firewall filter add action="drop" chain="input" comment="input_drop_default"
/ip firewall filter add action="accept" chain="forward" comment="forward_accept_established_related" connection-state="established,related"
/ip firewall filter add action="drop" chain="forward" comment="forward_drop_invalid" connection-state="invalid"
/ip firewall filter add action="accept" chain="forward" comment="forward_accept_forwarded_wiki_tcp" connection-nat-state="dstnat" dst-address="10.10.0.10" dst-port="443" in-interface-list="wan" out-interface="vlan10" protocol="tcp"
/ip firewall filter add action="jump" chain="forward" comment="forward_jump_guest" in-interface="vlan30" jump-target="from-guest"
/ip firewall filter add action="jump" chain="forward" comment="forward_jump_home" in-interface="vlan10" jump-target="from-home"
/ip firewall filter add action="jump" chain="forward" comment="forward_jump_things" in-interface="vlan20" jump-target="from-things"
/ip firewall filter add action="drop" chain="forward" comment="forward_drop_broadcast" dst-address-type="broadcast,multicast"
/ip firewall filter add action="drop" chain="forward" comment="forward_drop_chatter" dst-port="1900,5351,5678,15252,21027,27036" protocol="udp"
/ip firewall filter add action="log" chain="forward" comment="forward_log" limit="6/1m,12:packet" log-prefix="gate-fw forward-drop"
/ip firewall filter add action="drop" chain="forward" comment="forward_drop_default"
/ip firewall filter add action="accept" chain="from-guest" comment="forward_accept_guest_to_printer_tcp" dst-address="10.20.0.20" dst-port="631" out-interface="vlan20" protocol="tcp"
/ip firewall filter add action="accept" chain="from-guest" comment="forward_accept_guest_to_printer_udp" dst-address="10.20.0.20" dst-port="161" out-interface="vlan20" protocol="udp"
/ip firewall filter add action="accept" chain="from-guest" comment="forward_accept_guest_to_wan" out-interface-list="wan"
/ip firewall filter add action="accept" chain="from-home" comment="forward_accept_home"
/ip firewall filter add action="accept" chain="from-things" comment="forward_accept_things_to_wan" out-interface-list="wan"
/ip firewall nat add action="masquerade" chain="srcnat" comment="postrouting_masquerade" out-interface-list="wan"
/ip firewall nat add action="dst-nat" chain="dstnat" comment="prerouting_forward_wiki_tcp" dst-address-type="local" dst-port="443" in-interface-list="wan" protocol="tcp" to-addresses="10.10.0.10"
/ip dhcp-client add check-gateway="ping" comment="isp" default-route-distance=1 disabled=no interface="ether1"
/interface wifi security add authentication-types="wpa2-psk,wpa3-psk" name="gate-home" passphrase=$"wifi-home"
/interface wifi datapath add bridge="bridge" name="gate-home" vlan-id=10
/interface wifi configuration add datapath="gate-home" hide-ssid=no mode="ap" name="gate-home" security="gate-home" ssid="Home"
/interface wifi security add authentication-types="wpa2-psk,wpa3-psk" name="gate-guest" passphrase=$"wifi-guest"
/interface wifi datapath add bridge="bridge" name="gate-guest" vlan-id=30
/interface wifi configuration add datapath="gate-guest" hide-ssid=no mode="ap" name="gate-guest" security="gate-guest" ssid="Guest"
/interface wifi set [find name="wifi1"] configuration="gate-home" datapath="gate-home" disabled=no security="gate-home" security.authentication-types="wpa2-psk,wpa3-psk" security.passphrase=$"wifi-home"
/interface wifi set [find name="wifi2"] configuration="gate-home" datapath="gate-home" disabled=no security="gate-home" security.authentication-types="wpa2-psk,wpa3-psk" security.passphrase=$"wifi-home"
/interface wifi add configuration="gate-guest" disabled=no master-interface="wifi1" name="wifi1-guest"
/interface wifi add configuration="gate-guest" disabled=no master-interface="wifi2" name="wifi2-guest"
/interface bridge set [find name="bridge"] vlan-filtering=yes
