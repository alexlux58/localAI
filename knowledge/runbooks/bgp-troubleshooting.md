# BGP Troubleshooting

## Quick checks
- show bgp summary
- show ip route <prefix>
- verify neighbor state
- verify next-hop reachability
- check import/export policy
- check local-pref, MED, AS path, communities
- verify TTL, update-source, multihop, source IP

## Validation commands
Cisco:
- show ip bgp summary
- show ip bgp neighbors
- show ip route

Juniper:
- show bgp summary
- show route protocol bgp
- show configuration protocols bgp

Arista:
- show ip bgp summary
- show ip bgp neighbors
- show ip route
