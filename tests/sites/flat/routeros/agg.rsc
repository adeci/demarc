# agg, a CRS326-24S+2Q+RM: its whole configuration, for a device with none.
:if ([:len $"routeros-admin"] = 0) do={ :error "agg: the variable routeros-admin is not set" }
{ :local waited 0; :while (([:len [/interface ethernet find]] < 33)) do={ :if ($waited = 60) do={ :error "agg: its interfaces did not appear" }; :delay 1s; :set waited ($waited + 1) } }
/system identity set name="agg"
/user add group="full" name="alex" password=$"routeros-admin"
/user set [find name="admin"] disabled=yes password=$"routeros-admin"
/ip dhcp-client option add code=61 name="clientid_name" value="0x00616767"
/ip dhcp-client add dhcp-options="hostname,clientid_name" disabled=no interface="ether1"
/ip service set [find name="ssh"] address="192.168.88.0/24" port=22
/ip service set [find name="api"] address="192.168.88.0/24" port=8728
/system clock set time-zone-autodetect=no
/system ntp client set enabled=yes servers="192.168.88.1"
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
/interface bridge port add bridge="bridge" comment="core sfp-sfpplus2" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus1"
/interface bridge port add bridge="bridge" comment="node3" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus2"
/interface bridge port add bridge="bridge" comment="node4" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus3"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus4"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus5"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus6"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus7"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus8"
/interface bridge port add bridge="bridge" comment="hv1 enp4s0f0" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus9"
/interface bridge port add bridge="bridge" comment="hv1 enp4s0f1" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus10"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus11"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus12"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus13"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus14"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus15"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus16"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus17"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus18"
/interface bridge port add bridge="bridge" comment="hv2 eno5np0" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus19"
/interface bridge port add bridge="bridge" comment="hv2 eno6np1" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus20"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus21"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus22"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus23"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="sfp-sfpplus24"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="qsfpplus1-1"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="qsfpplus1-2"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="qsfpplus1-3"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="qsfpplus1-4"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="qsfpplus2-1"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="qsfpplus2-2"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="qsfpplus2-3"
/interface bridge port add bridge="bridge" frame-types="admit-only-untagged-and-priority-tagged" ingress-filtering=yes interface="qsfpplus2-4"
/interface bridge set [find name="bridge"] vlan-filtering=yes
