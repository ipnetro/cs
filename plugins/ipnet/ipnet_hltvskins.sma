/*
 * IP-NET HLTV Skins — skinurile csgoclassy se văd și pe HLTV (AMX Mod X 1.10)
 *
 * Clientul conectat la HLTV nu primește v_model de la server. Îl calculează din p_model:
 *   ".../p_x.mdl" -> ".../v_x.mdl", iar ambele trebuie să fie precache.
 * Pluginul face pentru fiecare skin cu fișier propriu un p_ cu același nume (copie după p_ standard)
 * și îl pune jucătorului când ține skinul în mână. În joc arma arată la fel ca înainte.
 *
 * Skinurile care stau mai multe într-un fișier (bodypart 0, 1, 2...) sunt sărite: HLTV ar arăta mereu prima variantă.
 * Trebuie să fie ULTIMUL în plugins.ini, ca să știe câte modele sunt deja încărcate (motorul are maxim 512).
 *
 * Cvar: ipnet_hltvskins 1    Comandă server: ipnet_hltvskins_status
 */
#include <amxmodx>
#include <amxmisc>
#include <fakemeta>

#define PLUGIN  "IP-NET HLTV Skins"
#define VERSION "1.0"
#define AUTHOR  "IP-NET"

#define MODEL_LIMIT 512
#define MODEL_RESERVE 190   // loc lăsat pentru armele standard și modelele hărții, care se încarcă după pluginuri

new Trie:g_p;               // v_model -> p_model
new g_count, g_skipped, g_maxIndex, g_pOn;
new g_lastV[33], g_lastW[33];

public plugin_precache()
{
	register_forward(FM_PrecacheModel, "fw_precache_model", 1);
	g_p = TrieCreate();

	new path[160], line[256], a[8], b[128], c[128], junk[8], body[8];
	get_configsdir(path, charsmax(path));
	add(path, charsmax(path), "/csgoclassy.ini");
	new f = fopen(path, "rt");
	if (!f) { log_amx("[hltvskins] lipseste %s", path); return; }
	while (!feof(f))
	{
		fgets(f, line, charsmax(line));
		trim(line);
		if (line[0] != '"' || contain(line, ".mdl") == -1) continue;
		body[0] = 0;
		parse(line, a, charsmax(a), b, charsmax(b), c, charsmax(c), junk, charsmax(junk), junk, charsmax(junk), junk, charsmax(junk), body, charsmax(body));
		if (equal(b, "models/", 7)) add_skin(str_to_num(a), b);                     // [DEFAULT]
		else if (equal(c, "models/", 7) && equal(body, "-1")) add_skin(str_to_num(a), c);
	}
	fclose(f);
}

public fw_precache_model(const model[])
{
	new idx = get_orig_retval();
	if (idx > g_maxIndex) g_maxIndex = idx;
	return FMRES_IGNORED;
}

add_skin(weapon, const v[])
{
	new p[128], std[64], wname[32], slash = -1;
	if (weapon < 1 || weapon > 30 || contain(v, "..") != -1 || TrieKeyExists(g_p, v) || !file_exists(v)) return;
	copy(p, charsmax(p), v);
	for (new i = 0; p[i]; i++) if (p[i] == '/') slash = i;
	if (p[slash + 1] != 'v' || p[slash + 2] != '_') return;
	p[slash + 1] = 'p';

	new idx = precache_model(v);   // deja încărcat de csgoclassy, aflăm doar indexul
	if (g_maxIndex < idx) g_maxIndex = idx;
	if (g_maxIndex + 1 > MODEL_LIMIT - MODEL_RESERVE) { g_skipped++; return; }

	if (!file_exists(p))
	{
		get_weaponname(weapon, wname, charsmax(wname));
		replace(wname, charsmax(wname), "weapon_", "");
		if (equal(wname, "mp5navy")) copy(wname, charsmax(wname), "mp5");
		formatex(std, charsmax(std), "models/p_%s.mdl", wname);
		if (!file_exists(std) || !copy_file(std, p)) { log_amx("[hltvskins] nu pot face %s din %s", p, std); return; }
	}
	idx = precache_model(p);
	if (g_maxIndex < idx) g_maxIndex = idx;
	TrieSetString(g_p, v, p);
	g_count++;
}

bool:copy_file(const from[], const to[])
{
	new size = file_size(from), done = 0, n, buf[1024];
	new a = fopen(from, "rb");
	if (!a) return false;
	new b = fopen(to, "wb");
	if (!b) { fclose(a); return false; }
	while (done < size)
	{
		n = fread_blocks(a, buf, min(sizeof buf, size - done), BLOCK_BYTE);
		if (n <= 0) break;
		fwrite_blocks(b, buf, n, BLOCK_BYTE);
		done += n;
	}
	fclose(a);
	fclose(b);
	if (done == size && file_size(to) == size) return true;
	delete_file(to);
	return false;
}

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);
	g_pOn = register_cvar("ipnet_hltvskins", "1");
	register_srvcmd("ipnet_hltvskins_status", "cmd_status");
	register_forward(FM_PlayerPostThink, "fw_postthink", 1);
	log_amx("[hltvskins] %d skinuri pregatite pentru HLTV, %d sarite (limita de modele)", g_count, g_skipped);
}

public client_putinserver(id)
{
	g_lastV[id] = 0;
	g_lastW[id] = 0;
}

public fw_postthink(id)
{
	if (id < 1 || id > 32) return FMRES_IGNORED;
	new v = pev(id, pev_viewmodel), w = pev(id, pev_weaponmodel);
	if (v == g_lastV[id] && w == g_lastW[id]) return FMRES_IGNORED;
	g_lastV[id] = v;
	g_lastW[id] = w;
	if (!get_pcvar_num(g_pOn) || !is_user_alive(id)) return FMRES_IGNORED;

	static vm[128], wm[128], p[128];
	pev(id, pev_viewmodel2, vm, charsmax(vm));
	if (!vm[0] || !TrieGetString(g_p, vm, p, charsmax(p))) return FMRES_IGNORED;
	pev(id, pev_weaponmodel2, wm, charsmax(wm));
	if (!wm[0] || contain(wm, "shield") != -1 || equal(wm, p)) return FMRES_IGNORED;
	set_pev(id, pev_weaponmodel2, p);
	g_lastW[id] = pev(id, pev_weaponmodel);
	return FMRES_IGNORED;
}

public cmd_status()
{
	new players[32], num, vm[128], wm[128], p[128], ok = 0;
	get_players(players, num, "ah");
	for (new i = 0; i < num; i++)
	{
		pev(players[i], pev_viewmodel2, vm, charsmax(vm));
		pev(players[i], pev_weaponmodel2, wm, charsmax(wm));
		if (TrieGetString(g_p, vm, p, charsmax(p)) && equal(p, wm)) ok++;
		else server_print("[hltvskins] standard: %s %s", vm, wm);
	}
	server_print("[hltvskins] vii %d, vizibili pe HLTV %d; p_ %d, sarite %d, modele %d/512", num, ok, g_count, g_skipped, g_maxIndex);
	return PLUGIN_HANDLED;
}
