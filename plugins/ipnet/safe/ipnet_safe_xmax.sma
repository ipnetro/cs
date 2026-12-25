// IP-NET Safe Natives (XMAX): napalm_nades.amxx citeste date de la entitatea 0 cand cel care a aruncat grenada a iesit.
// In napalm_nades.amxx numele "get_pdata_int" a fost inlocuit cu "ipn_pdata_int" (originalul: .bak-ipnet-safe).
#include <amxmodx>
#include <fakemeta>

public plugin_natives()
	register_native("ipn_pdata_int", "native_pdata")

public plugin_init()
	register_plugin("IP-NET Safe Natives", "1.0", "IP-NET")

public native_pdata(plugin, params)
{
	new ent = get_param(1)
	if (ent < 1 || pev_valid(ent) != 2) return 0
	return get_pdata_int(ent, get_param(2), get_param(3), get_param(4))
}
