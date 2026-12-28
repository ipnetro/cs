/*
 * IP-NET HLTV Skins 3.1: skinurile csgoclassy se văd și pe HLTV (AMX Mod X 1.10)
 *
 * Clientul conectat la HLTV nu primește v_model de la server. Îl calculează din p_model:
 *   ".../p_x.mdl" -> ".../v_x.mdl", iar ambele trebuie să fie precache.
 * Pluginul face pentru fiecare skin cu fișier propriu un p_ cu același nume (copie după p_ standard)
 * și îl pune jucătorului când ține skinul în mână. În joc arma arată la fel ca înainte.
 *
 * Motorul acceptă maxim 512 modele pe hartă. Versiunile 1.0 și 2.2 au depășit limita și au oprit serverul.
 * Măsurat pe css_dust2 (lista de resurse din demo-ul HLTV): 417 locuri ocupate fără noi. De la o hartă la alta diferă numărul de modele din hartă,
 * pe care îl citim din .bsp. Adăugăm cel mult MAX_P fișiere p_, cele mai folosite, și lăsăm RESERVE locuri libere.
 * Pluginul nu cere niciun model în afară de aceste p_. Dacă încărcarea hărții cade, harta rămâne fără p_.
 *
 * Skinurile care stau mai multe într-un fișier (bodypart 0, 1, 2...) nu se pot arăta exact, HLTV ar arăta mereu
 * prima variantă. Pentru ele se arată arma [DEFAULT] din csgoclassy.
 *
 * Fișiere: data/ipnet_hltvskins/<harta>.txt, use.txt
 * Cvar: ipnet_hltvskins 1    Comandă server: ipnet_hltvskins_status
 */
#include <amxmodx>
#include <amxmisc>
#include <fakemeta>

#define PLUGIN  "IP-NET HLTV Skins"
#define VERSION "3.1"
#define AUTHOR  "IP-NET"

#define MODEL_LIMIT 512
#define RESERVE     50            // locuri lăsate mereu libere
#define MAX_P       20            // cel mult atâtea p_ pe hartă
#define REF_MAP     "css_dust2"   // harta pe care s-a măsurat
#define REF_TOTAL   417
#define MAX_SKINS   256

enum _:Skin { S_USE, S_WEAPON, S_V[96] };

new Array:g_skins, Trie:g_p, Trie:g_use;
new Trie:g_src;             // v_ din mână -> v_ arătat pe HLTV
new g_dir[128], g_map[64], g_mapFile[192];
new g_count, g_skipped, g_budget, g_total, g_pOn, bool:g_blocked;
new g_lastV[33], g_lastW[33];

public plugin_precache()
{
	g_p = TrieCreate();
	g_use = TrieCreate();
	g_src = TrieCreate();
	g_skins = ArrayCreate(Skin);

	get_datadir(g_dir, charsmax(g_dir));
	add(g_dir, charsmax(g_dir), "/ipnet_hltvskins");
	if (!dir_exists(g_dir)) mkdir(g_dir);
	get_mapname(g_map, charsmax(g_map));
	formatex(g_mapFile, charsmax(g_mapFile), "%s/%s.txt", g_dir, g_map);

	load_use();
	load_skins();

	// "loading" rămas în fișierul hărții înseamnă că încărcarea trecută a căzut
	new line[32];
	new f = fopen(g_mapFile, "rt");
	if (f) { fgets(f, line, charsmax(line)); fclose(f); trim(line); }
	if (equal(line, "loading") || equal(line, "blocked"))
	{
		g_blocked = true;
		save_map("blocked");
		log_amx("[hltvskins] %s: incarcarea anterioara a cazut, nu mai adaug modele aici", g_map);
		return;
	}

	new ref = bsp_models(REF_MAP), cur = bsp_models(g_map);
	if (ref < 1 || cur < 1) { log_amx("[hltvskins] nu pot citi harta, nu adaug modele"); return; }
	g_total = REF_TOTAL - ref + cur;
	g_budget = min(MAX_P, MODEL_LIMIT - RESERVE - g_total);
	if (g_budget < 1) { g_budget = 0; log_amx("[hltvskins] %s: cam %d modele, nu mai este loc", g_map, g_total); return; }

	save_map("loading");
	new s[Skin];
	for (new i = 0; i < ArraySize(g_skins); i++)
	{
		ArrayGetArray(g_skins, i, s);
		if (g_count >= g_budget) { g_skipped++; continue; }
		add_p(s[S_WEAPON], s[S_V]);
	}
}

// Numărul de modele din .bsp: lump 14, câte 64 de octeți de model
bsp_models(const map[])
{
	new path[96], v[2];
	formatex(path, charsmax(path), "maps/%s.bsp", map);
	new f = fopen(path, "rb");
	if (!f) return 0;
	fread(f, v[0], BLOCK_INT);
	if (v[0] != 30) { fclose(f); return 0; }
	fseek(f, 4 + 14 * 8 + 4, SEEK_SET);
	fread(f, v[1], BLOCK_INT);
	fclose(f);
	return v[1] / 64;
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
	new path[160], line[256], a[8], b[128], c[128], def[31][96], model[96], n;
	new Trie:lines = TrieCreate(), Array:models = ArrayCreate(96), Array:weapons = ArrayCreate(1);
	get_configsdir(path, charsmax(path));
	add(path, charsmax(path), "/csgoclassy/csgoclassy.ini");
	new f = fopen(path, "rt");
	if (!f) { log_amx("[hltvskins] lipseste %s", path); return; }
	while (!feof(f))
	{
		fgets(f, line, charsmax(line));
		trim(line);
		if (line[0] != '"' || contain(line, ".mdl") == -1) continue;
		parse(line, a, charsmax(a), b, charsmax(b), c, charsmax(c));
		new w = str_to_num(a);
		if (w < 1 || w > 30) continue;
		if (equal(b, "models/", 7))                 // [DEFAULT]
		{
			if (!def[w][0]) copy(def[w], charsmax(def[]), b);
			list_skin(w, b);
		}
		else if (equal(c, "models/", 7))            // [SKINS]
		{
			if (!TrieGetCell(lines, c, n)) { n = 0; ArrayPushString(models, c); ArrayPushCell(weapons, w); }
			TrieSetCell(lines, c, n + 1);
		}
	}
	fclose(f);

	for (new i = 0; i < ArraySize(models); i++)
	{
		ArrayGetString(models, i, model, charsmax(model));
		new w = ArrayGetCell(weapons, i);
		if (TrieGetCell(lines, model, n) && n == 1) list_skin(w, model);
		else if (def[w][0] && !TrieKeyExists(g_src, model)) TrieSetString(g_src, model, def[w]);
	}
	TrieDestroy(lines);
	ArrayDestroy(models);
	ArrayDestroy(weapons);
	ArraySortEx(g_skins, "sort_use");
}

list_skin(weapon, const v[])
{
	new s[Skin], p[128];
	if (contain(v, "..") != -1 || strlen(v) > charsmax(s[S_V]) || ArraySize(g_skins) >= MAX_SKINS) return;
	if (TrieKeyExists(g_src, v) || !p_name(v, p, charsmax(p)) || !file_exists(v)) return;
	TrieSetString(g_src, v, v);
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
	fputs(f, state_);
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
	if (!g_blocked) save_map("ok");
	log_amx("[hltvskins] %s: cam %d modele, %d p_ adaugate, %d sarite", g_map, g_total, g_count, g_skipped);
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

	static vm[128], src[96], wm[128], p[128], n;
	pev(id, pev_viewmodel2, vm, charsmax(vm));
	if (!vm[0] || !TrieGetString(g_src, vm, src, charsmax(src))) return FMRES_IGNORED;
	if (changed)
	{
		if (!TrieGetCell(g_use, src, n)) n = 0;
		TrieSetCell(g_use, src, n + 1);
	}
	if (!get_pcvar_num(g_pOn) || !TrieGetString(g_p, src, p, charsmax(p))) return FMRES_IGNORED;
	pev(id, pev_weaponmodel2, wm, charsmax(wm));
	if (!wm[0] || contain(wm, "shield") != -1 || equal(wm, p)) return FMRES_IGNORED;
	set_pev(id, pev_weaponmodel2, p);
	g_lastW[id] = pev(id, pev_weaponmodel);
	return FMRES_IGNORED;
}

public cmd_status()
{
	new players[32], num, vm[128], src[96], wm[128], p[128], ok = 0;
	get_players(players, num, "ah");
	for (new i = 0; i < num; i++)
	{
		pev(players[i], pev_viewmodel2, vm, charsmax(vm));
		pev(players[i], pev_weaponmodel2, wm, charsmax(wm));
		if (TrieGetString(g_src, vm, src, charsmax(src)) && TrieGetString(g_p, src, p, charsmax(p)) && equal(p, wm)) ok++;
		else server_print("[hltvskins] standard: %s %s", vm, wm);
	}
	server_print("[hltvskins] %s %s: vii %d, vizibili pe HLTV %d; p_ %d, sarite %d, modele %d+%d/512%s",
		VERSION, g_map, num, ok, g_count, g_skipped, g_total, g_count, g_blocked ? ", blocat" : "");
	return PLUGIN_HANDLED;
}
