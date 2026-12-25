// IP-NET Safe Natives (Classy): csgoclassyquests.amxx da scraps si jucatorilor nelogati, iar csgoclassy da eroare.
// In csgoclassyquests.amxx numele "set_user_scraps" a fost inlocuit cu "ipn_user_scraps" (originalul: .bak-ipnet-safe).
// Recompensa se tine minte si se da dupa logare (pana iese de pe server sau se schimba harta).
#include <amxmodx>

native is_user_logged(id)
native get_user_scraps(id)
native set_user_scraps(id, amount)

new g_pending[MAX_PLAYERS + 1]

public plugin_natives()
	register_native("ipn_user_scraps", "native_scraps")

public plugin_init()
{
	register_plugin("IP-NET Safe Natives", "1.0", "IP-NET")
	set_task(5.0, "give_pending", .flags = "b")
}

public client_putinserver(id) g_pending[id] = 0
public client_disconnected(id) g_pending[id] = 0

public native_scraps(plugin, params)
{
	new id = get_param(1), amount = get_param(2)
	if (id < 1 || id > MaxClients || !is_user_connected(id)) return 0
	if (is_user_logged(id)) return set_user_scraps(id, amount)
	new add = amount - get_user_scraps(id)
	if (add > 0) g_pending[id] += add
	return 0
}

public give_pending()
{
	for (new id = 1; id <= MaxClients; id++)
	{
		if (!g_pending[id] || !is_user_connected(id) || !is_user_logged(id)) continue
		set_user_scraps(id, get_user_scraps(id) + g_pending[id])
		g_pending[id] = 0
	}
}
