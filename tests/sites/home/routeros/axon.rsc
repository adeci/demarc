# axon, a CRS310-8G+2S+IN: its whole configuration, for a device with none.
:if ([:len $"routeros-admin"] = 0) do={ :error "axon: the variable routeros-admin is not set" }
:if ([:len $"routeros-exporter"] = 0) do={ :error "axon: the variable routeros-exporter is not set" }
{ :local waited 0; :while (([:len [/interface ethernet find]] < 10)) do={ :if ($waited = 60) do={ :error "axon: its interfaces did not appear" }; :delay 1s; :set waited ($waited + 1) } }
/system identity set name="axon"
/user set [find name="admin"] password=$"routeros-admin"
/ip dhcp-client option add code=61 name="clientid_name" value="0x0061786f6e"
/ip dhcp-client add dhcp-options="hostname,clientid_name" disabled=no interface="sfp-sfpplus1"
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
/interface bridge add name="bridge" vlan-filtering=no
/interface vlan add interface="sfp-sfpplus1" name="sfp-sfpplus1-v30" vlan-id=30
/interface vlan add interface="sfp-sfpplus1" name="sfp-sfpplus1-v20" vlan-id=20
/interface vlan add interface="sfp-sfpplus1" name="sfp-sfpplus1-v10" vlan-id=10
/interface vlan add interface="sfp-sfpplus1" name="sfp-sfpplus1-v40" vlan-id=40
/interface bridge port add bridge="bridge" comment="lachesis" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether1" pvid=40
/interface bridge port add bridge="bridge" comment="aero" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether2" pvid=10
/interface bridge port add bridge="bridge" comment="clotho" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether3" pvid=10
/interface bridge port add bridge="bridge" comment="malum dock" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether4" pvid=30
/interface bridge port add bridge="bridge" comment="atropos" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether5" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether6" pvid=10
/interface bridge port add bridge="bridge" comment="praxis" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether7" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether8" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus2" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus1-v30" pvid=30
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus1-v20" pvid=20
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus1-v10" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus1-v40" pvid=40
/interface bridge vlan add bridge="bridge" tagged="bridge" untagged="ether2,ether3,ether5,ether6,ether7,ether8,sfp-sfpplus2,sfp-sfpplus1-v10" vlan-ids="10"
/interface bridge vlan add bridge="bridge" tagged="bridge" untagged="sfp-sfpplus1-v20" vlan-ids="20"
/interface bridge vlan add bridge="bridge" tagged="bridge" untagged="ether4,sfp-sfpplus1-v30" vlan-ids="30"
/interface bridge vlan add bridge="bridge" tagged="bridge" untagged="ether1,sfp-sfpplus1-v40" vlan-ids="40"
/interface bridge vlan add bridge="bridge" tagged="bridge" vlan-ids="99"
/interface bridge set [find name="bridge"] vlan-filtering=yes
