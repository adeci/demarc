# zephyr, a cAP-ax: its whole configuration, for a device with none.
:if ([:len $"routeros-admin"] = 0) do={ :error "zephyr: the variable routeros-admin is not set" }
:if ([:len $"routeros-exporter"] = 0) do={ :error "zephyr: the variable routeros-exporter is not set" }
:if ([:len $"wifi-guests"] = 0) do={ :error "zephyr: the variable wifi-guests is not set" }
:if ([:len $"wifi-home"] = 0) do={ :error "zephyr: the variable wifi-home is not set" }
:if ([:len $"wifi-things"] = 0) do={ :error "zephyr: the variable wifi-things is not set" }
{ :local waited 0; :while (([:len [/interface ethernet find]] < 2) || ([:len [/interface wifi find]] < 2)) do={ :if ($waited = 60) do={ :error "zephyr: its interfaces did not appear" }; :delay 1s; :set waited ($waited + 1) } }
/system identity set name="zephyr"
/user set [find name="admin"] password=$"routeros-admin"
/ip dhcp-client option add code=61 name="clientid_name" value="0x007a6570687972"
/ip dhcp-client add dhcp-options="hostname,clientid_name" disabled=no interface="ether1"
/ip service set [find name="ssh"] address="10.99.0.0/24" port=22
/ip service set [find name="api"] address="10.99.0.0/24" port=8728
/system clock set time-zone-autodetect=no
/system ntp client set enabled=yes servers="10.99.0.1"
/ipv6 settings set disable-ipv6=yes
/user group add comment="Prometheus read-only API — Managed by Terraform" name="prometheus" policy="api,read"
/user add address="10.99.0.1/32" comment="Prometheus read-only API — Managed by Terraform" disabled=no group="prometheus" name="prometheus" password=$"routeros-exporter"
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
/interface bridge add name="bridge-trusted"
/interface vlan add interface="ether1" name="vlan10" vlan-id=10
/interface bridge port add bridge="bridge-trusted" interface="vlan10"
/interface bridge add name="bridge-guest"
/interface vlan add interface="ether1" name="vlan30" vlan-id=30
/interface bridge port add bridge="bridge-guest" interface="vlan30"
/interface bridge add name="bridge-iot"
/interface vlan add interface="ether1" name="vlan20" vlan-id=20
/interface bridge port add bridge="bridge-iot" interface="vlan20"
/interface wifi security add authentication-types="wpa2-psk,wpa3-psk" name="zephyr-main" passphrase=$"wifi-home"
/interface wifi datapath add bridge="bridge-trusted" name="zephyr-main"
/interface wifi configuration add country="United States" datapath="zephyr-main" hide-ssid=no mode="ap" name="zephyr-main" security="zephyr-main" ssid="Home"
/interface wifi security add authentication-types="wpa2-psk,wpa3-psk" name="zephyr-guest" passphrase=$"wifi-guests"
/interface wifi datapath add bridge="bridge-guest" name="zephyr-guest"
/interface wifi configuration add country="United States" datapath="zephyr-guest" hide-ssid=no mode="ap" name="zephyr-guest" security="zephyr-guest" ssid="Guests"
/interface wifi security add authentication-types="wpa2-psk,wpa3-psk" name="zephyr-iot" passphrase=$"wifi-things"
/interface wifi datapath add bridge="bridge-iot" name="zephyr-iot"
/interface wifi configuration add country="United States" datapath="zephyr-iot" hide-ssid=yes mode="ap" name="zephyr-iot" security="zephyr-iot" ssid="Things"
/interface wifi set [find name="wifi1"] configuration="zephyr-main" datapath="zephyr-main" disabled=no security="zephyr-main" security.authentication-types="wpa2-psk,wpa3-psk" security.passphrase=$"wifi-home"
/interface wifi set [find name="wifi2"] configuration="zephyr-main" datapath="zephyr-main" disabled=no security="zephyr-main" security.authentication-types="wpa2-psk,wpa3-psk" security.passphrase=$"wifi-home"
/interface wifi add configuration="zephyr-guest" disabled=no master-interface="wifi1" name="wifi1-guest"
/interface wifi add configuration="zephyr-iot" disabled=no master-interface="wifi1" name="wifi1-iot"
/interface wifi add configuration="zephyr-guest" disabled=no master-interface="wifi2" name="wifi2-guest"
/interface wifi add configuration="zephyr-iot" disabled=no master-interface="wifi2" name="wifi2-iot"
/interface wifi access-list add action="reject" comment="Blocked — Managed by Terraform" mac-address="52:54:00:00:00:0A"
