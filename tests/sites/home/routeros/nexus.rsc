# nexus, a CRS328-24P-4S+RM: its whole configuration, for a device with none.
:if ([:len $"routeros-admin"] = 0) do={ :error "nexus: the variable routeros-admin is not set" }
:if ([:len $"routeros-exporter"] = 0) do={ :error "nexus: the variable routeros-exporter is not set" }
{ :local waited 0; :while (([:len [/interface ethernet find]] < 28)) do={ :if ($waited = 60) do={ :error "nexus: its interfaces did not appear" }; :delay 1s; :set waited ($waited + 1) } }
/system identity set name="nexus"
/user set [find name="admin"] password=$"routeros-admin"
/ip dhcp-client option add code=61 name="clientid_name" value="0x006e65787573"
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
/interface ethernet set [find default-name="ether2"] name="ether2" poe-out="auto-on"
/interface ethernet set [find default-name="ether3"] name="ether3" poe-out="auto-on"
/interface bridge add name="bridge" vlan-filtering=no
/interface bridge port add bridge="bridge" comment="zephyr ether1" frame-types="admit-all" ingress-filtering=yes interface="ether2" pvid=99
/interface bridge port add bridge="bridge" comment="nimbus ether1" frame-types="admit-all" ingress-filtering=yes interface="ether3" pvid=99
/interface bridge port add bridge="bridge" comment="kat-laptop" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether4" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether5" pvid=10
/interface bridge port add bridge="bridge" comment="sequoia" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether6" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether7" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether8" pvid=10
/interface bridge port add bridge="bridge" comment="printer" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether9" pvid=10
/interface bridge port add bridge="bridge" comment="leviathan-idrac" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether10" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether11" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether12" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether13" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether14" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether15" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether16" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether17" pvid=10
/interface bridge port add bridge="bridge" comment="bramble" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether18" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether19" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether20" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether21" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether22" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether23" pvid=10
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="ether24" pvid=10
/interface bridge port add bridge="bridge" comment="janus sfpPlus2" frame-types="admit-only-vlan-tagged" ingress-filtering=yes interface="sfp-sfpplus1"
/interface bridge port add bridge="bridge" comment="axon sfp-sfpplus1" frame-types="admit-all" ingress-filtering=yes interface="sfp-sfpplus2" pvid=99
/interface bridge port add bridge="bridge" comment="leviathan eno12399np0" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus3" pvid=10
/interface bridge port add bridge="bridge" comment="leviathan eno12409np1" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus4" pvid=50
/interface bridge vlan add bridge="bridge" tagged="bridge,ether2,ether3,sfp-sfpplus1,sfp-sfpplus2" untagged="ether4,ether5,ether6,ether7,ether8,ether9,ether10,ether11,ether12,ether13,ether14,ether15,ether16,ether17,ether18,ether19,ether20,ether21,ether22,ether23,ether24,sfp-sfpplus3" vlan-ids="10"
/interface bridge vlan add bridge="bridge" tagged="bridge,ether2,ether3,sfp-sfpplus1,sfp-sfpplus2" vlan-ids="20"
/interface bridge vlan add bridge="bridge" tagged="bridge,ether2,ether3,sfp-sfpplus1,sfp-sfpplus2" vlan-ids="30"
/interface bridge vlan add bridge="bridge" tagged="bridge,sfp-sfpplus1,sfp-sfpplus2" vlan-ids="40"
/interface bridge vlan add bridge="bridge" tagged="bridge,sfp-sfpplus1" untagged="sfp-sfpplus4" vlan-ids="50"
/interface bridge vlan add bridge="bridge" tagged="bridge,sfp-sfpplus1" untagged="ether2,ether3,sfp-sfpplus2" vlan-ids="99"
/interface bridge set [find name="bridge"] vlan-filtering=yes
