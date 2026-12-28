/*
 * IP-NET HLTV Skins 2.0: skinurile csgoclassy se văd și pe HLTV (AMX Mod X 1.10)
 *
 * Clientul conectat la HLTV nu primește v_model de la server. Îl calculează din p_model:
 *   ".../p_x.mdl" -> ".../v_x.mdl", iar ambele trebuie să fie precache.
 * Pluginul face pentru fiecare skin cu fișier propriu un p_ cu același nume (copie după p_ standard)
 * și îl pune jucătorului când ține skinul în mână. În joc arma arată la fel ca înainte.
 *
 * De ce 2.0: motorul acceptă maxim 512 modele pe hartă, iar 1.0 a depășit limita și a oprit serverul.
 * Acum, la prima încărcare a unei hărți, pluginul doar numără câte modele folosește harta (nu adaugă nimic).
 * La următoarele încărcări adaugă numai câte încap, cu rezervă, începând cu skinurile cele mai folosite.
 * Dacă serverul cade totuși în timpul încărcării, harta respectivă rămâne fără modele adăugate.
 *
 * Skinurile care stau mai multe într-un fișier (bodypart 0, 1, 2...) sunt sărite: HLTV ar arăta mereu prima variantă.
 *
 * Fișiere: data/ipnet_hltvskins/<harta>.txt, use.txt
 * Cvar: ipnet_hltvskins 1    Comandă server: ipnet_hltvskins_status
 */
#include <amxmodx>
#include <amxmisc>
#include <fakemeta>

#define PLUGIN  "IP-NET HLTV Skins"
#define VERSION "2.2"
#define AUTHOR  "IP-NET"

#define MODEL_LIMIT 512
#define RESERVE     24     // locuri lăsate mereu libere
#define MAX_SKINS   256

enum _:Skin { S_USE, S_WEAPON, S_V[96] };

new Array:g_skins, Array:g_all, Trie:g_p, Trie:g_use;
new g_dir[128], g_map[64], g_mapFile[192];
new g_count, g_skipped, g_budget, g_maxIndex, g_total, g_pOn, bool:g_blocked;
new g_lastV[33], g_lastW[33];

public plugin_precache()
{
	g_p = TrieCreate();
	g_use = TrieCreate();
	g_skins = ArrayCreate(Skin);
	g_all = ArrayCreate(128);
	register_forward(FM_PrecacheModel, "fw_precache_model", 1);

	get_datadir(g_dir, charsmax(g_dir));
	add(g_dir, charsmax(g_dir), "/ipnet_hltvskins");
	if (!dir_exists(g_dir)) mkdir(g_dir);
	get_mapname(g_map, charsmax(g_map));
	formatex(g_mapFile, charsmax(g_mapFile), "%s/%s.txt", g_dir, g_map);

	load_use();
	load_skins();

	// Linia din fișierul hărții: "<modele fără p_> <stare>"; starea "loading" rămasă înseamnă că încărcarea a căzut
	new line[64], total[8], state_[16];
	new f = fopen(g_mapFile, "rt");
	if (!f) return;
	fgets(f, line, charsmax(line));
	fclose(f);
	trim(line);
	parse(line, total, charsmax(total), state_, charsmax(state_));
	g_total = str_to_num(total);

	if (equal(state_, "ok")) return;      // numărat de 2.0, care nu vedea toate modelele
	if (!equal(state_, "ok2"))
	{
		g_blocked = true;
		save_map("blocked");
		log_amx("[hltvskins] %s: incarcarea anterioara a cazut, nu mai adaug modele aici", g_map);
		return;
	}
	g_budget = MODEL_LIMIT - RESERVE - g_total;
	if (g_total < 1 || g_budget < 1) { g_budget = 0; return; }

	save_map("loading");
	new s[Skin];
	for (new i = 0; i < ArraySize(g_skins); i++)
	{
		ArrayGetArray(g_skins, i, s);
		if (g_count >= g_budget) { g_skipped++; continue; }
		add_p(s[S_WEAPON], s[S_V]);
	}
}

public fw_precache_model(const model[])
{
	new idx = get_orig_retval();
	if (idx > g_maxIndex) g_maxIndex = idx;
	return FMRES_IGNORED;
}

load_use()
{
	new path[192], line[160], v[96], n[12];
	formatex(path, charsmax(path), "%s/use.txt", g_dir);
	new f = fopen(path, "rt");
	if (!f) return;
	while (!feof(f))
	{
		fgets(f, line, charsmax(line));
		trim(line);
		if (parse(line, n, charsmax(n), v, charsmax(v)) == 2) TrieSetCell(g_use, v, str_to_num(n));
	}
	fclose(f);
}

load_skins()
{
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
		if (equal(b, "models/", 7)) ArrayPushString(g_all, b);
		else if (equal(c, "models/", 7)) ArrayPushString(g_all, c);
		if (equal(b, "models/", 7)) list_skin(str_to_num(a), b);                     // [DEFAULT]
		else if (equal(c, "models/", 7) && equal(body, "-1")) list_skin(str_to_num(a), c);
	}
	fclose(f);
	ArraySortEx(g_skins, "sort_use");
}

list_skin(weapon, const v[])
{
	new s[Skin], p[128];
	if (weapon < 1 || weapon > 30 || contain(v, "..") != -1 || strlen(v) > charsmax(s[S_V]) || ArraySize(g_skins) >= MAX_SKINS) return;
	if (TrieKeyExists(g_p, v) || !p_name(v, p, charsmax(p)) || !file_exists(v)) return;
	TrieSetString(g_p, v, "");     // cunoscut, dar încă fără p_
	copy(s[S_V], charsmax(s[S_V]), v);
	s[S_WEAPON] = weapon;
	if (!TrieGetCell(g_use, v, s[S_USE])) s[S_USE] = 0;
	ArrayPushArray(g_skins, s);
}

public sort_use(Array:arr, const a[], const b[])
	return b[S_USE] - a[S_USE];

bool:p_name(const v[], p[], len)
{
	new slash = -1;
	copy(p, len, v);
	for (new i = 0; p[i]; i++) if (p[i] == '/') slash = i;
	if (slash == -1 || p[slash + 1] != 'v' || p[slash + 2] != '_') return false;
	p[slash + 1] = 'p';
	return true;
}

add_p(weapon, const v[])
{
	new p[128], std[64], wname[32];
	p_name(v, p, charsmax(p));
	if (!file_exists(p))
	{
		get_weaponname(weapon, wname, charsmax(wname));
		replace(wname, charsmax(wname), "weapon_", "");
		if (equal(wname, "mp5navy")) copy(wname, charsmax(wname), "mp5");
		formatex(std, charsmax(std), "models/p_%s.mdl", wname);
		if (!file_exists(std) || !copy_file(std, p)) { log_amx("[hltvskins] nu pot face %s din %s", p, std); return; }
	}
	precache_model(p);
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

save_map(const state_[])
{
	new f = fopen(g_mapFile, "wt");
	if (!f) return;
	fprintf(f, "%d %s^n", g_total, state_);
	fclose(f);
}

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);
	g_pOn = register_cvar("ipnet_hltvskins", "1");
	register_srvcmd("ipnet_hltvskins_status", "cmd_status");
	register_forward(FM_PlayerPostThink, "fw_postthink", 1);
}

public plugin_cfg()
{
	// Harta e încărcată. Modelele din hartă ("*1", "*2"...) nu trec prin forward, așa că le luăm din entități.
	new idx, max_ = global_get(glb_maxEntities);
	for (new e = 1; e < max_; e++)
	{
		if (!pev_valid(e)) continue;
		idx = pev(e, pev_modelindex);
		if (idx > g_maxIndex && idx < MODEL_LIMIT) g_maxIndex = idx;
	}
	// Skinurile puse de csgoclassy nu trec nici ele prin forward. Le cerem indexul; sunt deja încărcate de csgoclassy.
	new model[128];
	for (new i = 0; i < ArraySize(g_all); i++)
	{
		ArrayGetString(g_all, i, model, charsmax(model));
		if (!file_exists(model)) continue;
		idx = engfunc(EngFunc_PrecacheModel, model);
		if (idx > g_maxIndex) g_maxIndex = idx;
	}
	// Se păstrează cel mai mare număr văzut pe harta asta
	g_total = max(g_total, g_maxIndex + 1 - g_count);
	save_map(g_blocked ? "blocked" : "ok2");
	log_amx("[hltvskins] %s: %d modele fara p_, %d p_ adaugate, %d sarite", g_map, g_total, g_count, g_skipped);
}

public plugin_end()
{
	new path[192], s[Skin], n;
	formatex(path, charsmax(path), "%s/use.txt", g_dir);
	new f = fopen(path, "wt");
	if (!f) return;
	for (new i = 0; i < ArraySize(g_skins); i++)
	{
		ArrayGetArray(g_skins, i, s);
		if (TrieGetCell(g_use, s[S_V], n) && n > 0) fprintf(f, "%d ^"%s^"^n", n, s[S_V]);
	}
	fclose(f);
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
	new bool:changed = (v != g_lastV[id]);
	g_lastV[id] = v;
	g_lastW[id] = w;
	if (!is_user_alive(id)) return FMRES_IGNORED;

	static vm[128], wm[128], p[128], n;
	pev(id, pev_viewmodel2, vm, charsmax(vm));
	if (!vm[0] || !TrieGetString(g_p, vm, p, charsmax(p))) return FMRES_IGNORED;
	if (changed)
	{
		if (!TrieGetCell(g_use, vm, n)) n = 0;
		TrieSetCell(g_use, vm, n + 1);
	}
	if (!p[0] || !get_pcvar_num(g_pOn)) return FMRES_IGNORED;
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
		if (TrieGetString(g_p, vm, p, charsmax(p)) && p[0] && equal(p, wm)) ok++;
		else server_print("[hltvskins] standard: %s %s", vm, wm);
	}
	server_print("[hltvskins] %s %s: vii %d, vizibili pe HLTV %d; p_ %d, sarite %d, modele %d+%d/512%s",
		VERSION, g_map, num, ok, g_count, g_skipped, g_total, g_count, g_blocked ? ", blocat" : "");
	return PLUGIN_HANDLED;
}
