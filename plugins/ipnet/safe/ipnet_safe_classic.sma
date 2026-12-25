// IP-NET Safe Natives (Classic): miscstats.amxx cere echipa unui jucator care a iesit deja din joc.
// In miscstats.amxx numele "cs_get_user_team" a fost inlocuit cu "ipn_getuser_team" (originalul: .bak-ipnet-safe).
#include <amxmodx>
#include <cstrike>

public plugin_natives()
	register_native("ipn_getuser_team", "native_team")

public plugin_init()
	register_plugin("IP-NET Safe Natives", "1.0", "IP-NET")

public native_team(plugin, params)
{
	new id = get_param(1)
	if (id < 1 || id > MaxClients || !is_user_connected(id)) return 0
	return _:cs_get_user_team(id)
}
