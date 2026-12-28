/*
 * IP-NET HLTV Skins 4.3: skinurile csgoclassy se văd și pe HLTV (AMX Mod X 1.10)
 *
 * Clientul conectat la HLTV nu primește v_model de la server. Îl calculează din p_model:
 *   ".../p_x.mdl" -> ".../v_x.mdl", iar ambele trebuie să fie precache.
 * Pluginul face pentru fiecare skin cu fișier propriu un p_ cu același nume (copie după p_ standard)
 * și îl pune jucătorului când ține skinul în mână. În joc arma arată la fel ca înainte.
 *
 * Motorul acceptă maxim 512 modele pe hartă. Versiunile 1.0 și 2.2 au depășit limita și au oprit serverul.
 * Măsurat pe css_dust2 (lista de resurse din demo-ul HLTV): 417 locuri ocupate fără noi. De la o hartă la alta diferă numărul de modele din hartă,
 * pe care îl citim din .bsp. Adăugăm cel mult MAX_SLOTS modele, pentru skinurile cele mai folosite, și lăsăm RESERVE locuri libere.
 * Pluginul nu cere niciun model în afară de aceste p_. Dacă încărcarea hărții cade, harta rămâne fără p_.
 *
 * Skinurile care stau mai multe într-un fișier (body 0, 1, 2...): HLTV aruncă body-ul și ar arăta mereu primul.
 * Pentru ele există fișiere separate, models/csgoclassyv2/hltv/v_<fisier>_<body>.mdl. Un astfel de skin ocupă
 * două locuri (v_ și p_). Dacă skinul nu are fișier separat încărcat, se arată arma [DEFAULT] din csgoclassy.
 *
 * configs/ipnet_hltvskins.ini: ce se încarcă primul, câte o cheie pe linie (cale de la models/csgoclassyv2/, #body la
 * fișierele cu mai multe skinuri). Restul locurilor merg la cele mai folosite.
 * Native: ipnet_hltv_skin(const model[], body) = 1 dacă skinul se vede exact pe HLTV pe harta asta.
 * Fișiere: data/ipnet_hltvskins/<harta>.txt, use.txt
 * Cvar: ipnet_hltvskins 1    Comandă server: ipnet_hltvskins_status
 */
#include <amxmodx>
#include <amxmisc>
#include <fakemeta>

#pragma dynamic 32768

native getWeaponSkinId(id, weaponid);   // csgoclassy: numărul skinului ales, -1 fără skin

#define PLUGIN  "IP-NET HLTV Skins"
#define VERSION "4.3"
#define AUTHOR  "IP-NET"

#define MODEL_LIMIT 512
#define RESERVE     30            // locuri lăsate mereu libere
#define MAX_SLOTS   65            // cel mult atâtea modele adăugate pe hartă
#define SPLIT_DIR   "models/csgoclassyv2/hltv"
#define REF_MAP     "css_dust2"   // harta pe care s-a măsurat
#define REF_TOTAL   417
#define MAX_SKINS   512

enum _:Skin { S_USE, S_WEAPON, S_COST, S_KEY[96], S_V[96] };

new Array:g_skins, Trie:g_p, Trie:g_use, Trie:g_first;
new Trie:g_src;             // v_ din mână -> v_ [DEFAULT] sau el însuși
new Trie:g_bodies;          // v_ cu mai multe skinuri -> câte are
new g_dir[128], g_map[64], g_mapFile[192];
new g_count, g_skipped, g_budget, g_total, g_pOn, bool:g_blocked;
new g_lastV[33], g_lastW[33], g_lastB[33], g_body[33], Float:g_next[33];
new Array:g_idBody;   // skinurile în ordinea csgoclassy

public plugin_precache()
{
	g_p = TrieCreate();
	g_use = TrieCreate();
	g_first = TrieCreate();
	g_src = TrieCreate();
	g_bodies = TrieCreate();
	g_skins = ArrayCreate(Skin);
	g_idBody = ArrayCreate(1);

	get_datadir(g_dir, charsmax(g_dir));
	add(g_dir, charsmax(g_dir), "/ipnet_hltvskins");
	if (!dir_exists(g_dir)) mkdir(g_dir);
	get_mapname(g_map, charsmax(g_map));
	formatex(g_mapFile, charsmax(g_mapFile), "%s/%s.txt", g_dir, g_map);

	load_use();
	load_first();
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
	g_budget = min(MAX_SLOTS, MODEL_LIMIT - RESERVE - g_total);
	if (g_budget < 1) { g_budget = 0; log_amx("[hltvskins] %s: cam %d modele, nu mai este loc", g_map, g_total); return; }

	save_map("loading");
	new s[Skin];
	for (new i = 0; i < ArraySize(g_skins); i++)
	{
		ArrayGetArray(g_skins, i, s);
		if (g_count + s[S_COST] > g_budget) { g_skipped++; continue; }
		add_p(s);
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

load_first()
{
	new path[160], line[128], n;
	get_configsdir(path, charsmax(path));
	add(path, charsmax(path), "/ipnet_hltvskins.ini");
	new f = fopen(path, "rt");
	if (!f) return;
	while (!feof(f))
	{
		fgets(f, line, charsmax(line));
		trim(line);
		if (!line[0] || line[0] == ';') continue;
		format(line, charsmax(line), "models/csgoclassyv2/%s", line);
		TrieSetCell(g_first, line, n++);
	}
	fclose(f);
}

load_skins()
{
	new path[160], line[256], a[8], b[128], c[128], def[31][96], model[96], junk[8], body[8], n;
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
		body[0] = 0;
		parse(line, a, charsmax(a), b, charsmax(b), c, charsmax(c), junk, charsmax(junk), junk, charsmax(junk), body, charsmax(body));
		if (!equal(b, "models/", 7)) ArrayPushCell(g_idBody, str_to_num(body));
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
		if (TrieGetCell(lines, model, n) && n == 1) { list_skin(w, model); continue; }
		if (def[w][0] && !TrieKeyExists(g_src, model)) TrieSetString(g_src, model, def[w]);
		n = mdl_bodies(model);
		if (n < 2) continue;
		TrieSetCell(g_bodies, model, n);
		for (new k = 0; k < n; k++) list_split(w, model, k);
	}
	TrieDestroy(lines);
	ArrayDestroy(models);
	ArrayDestroy(weapons);
	ArraySortEx(g_skins, "sort_use");
}

list_skin(weapon, const v[])
{
	new p[128];
	if (TrieKeyExists(g_src, v) || !p_name(v, p, charsmax(p)) || !file_exists(v)) return;
	TrieSetString(g_src, v, v);
	push_skin(weapon, v, v, 1);
}

list_split(weapon, const model[], k)
{
	new v[96], key[96], slash;
	for (new i = 0; model[i]; i++) if (model[i] == '/') slash = i;
	formatex(v, charsmax(v), "%s%s", SPLIT_DIR, model[slash]);
	replace(v, charsmax(v), ".mdl", "");
	format(v, charsmax(v), "%s_%d.mdl", v, k);
	if (!file_exists(v)) return;
	formatex(key, charsmax(key), "%s#%d", model, k);
	push_skin(weapon, key, v, 2);
}

push_skin(weapon, const key[], const v[], cost)
{
	new s[Skin];
	if (contain(v, "..") != -1 || strlen(key) > 90 || strlen(v) > 90 || ArraySize(g_skins) >= MAX_SKINS) return;
	copy(s[S_KEY], charsmax(s[S_KEY]), key);
	copy(s[S_V], charsmax(s[S_V]), v);
	s[S_WEAPON] = weapon;
	s[S_COST] = cost;
	new line;
	if (TrieGetCell(g_first, key, line)) s[S_USE] = 1000000000 - line;
	else if (!TrieGetCell(g_use, key, s[S_USE])) s[S_USE] = 0;
	ArrayPushArray(g_skins, s);
}

// Câte skinuri are primul bodypart al unui .mdl
mdl_bodies(const model[])
{
	new v[4], f = fopen(model, "rb");
	if (!f) return 0;
	fseek(f, 208, SEEK_SET);
	fread(f, v[0], BLOCK_INT);
	fseek(f, v[0] + 64, SEEK_SET);
	fread(f, v[1], BLOCK_INT);
	fread(f, v[2], BLOCK_INT);
	fclose(f);
	return (v[2] == 1 && 0 < v[1] < 100) ? v[1] : 0;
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

add_p(const s[Skin])
{
	new p[128], std[64], wname[32];
	if (!p_name(s[S_V], p, charsmax(p))) return;
	if (!file_exists(p))
	{
		get_weaponname(s[S_WEAPON], wname, charsmax(wname));
		replace(wname, charsmax(wname), "weapon_", "");
		if (equal(wname, "mp5navy")) copy(wname, charsmax(wname), "mp5");
		formatex(std, charsmax(std), "models/p_%s.mdl", wname);
		if (!file_exists(std) || !copy_file(std, p)) { log_amx("[hltvskins] nu pot face %s din %s", p, std); return; }
	}
	if (s[S_COST] == 2) precache_model(s[S_V]);
	precache_model(p);
	TrieSetString(g_p, s[S_KEY], p);
	g_count += s[S_COST];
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

public plugin_natives()
{
	register_library("ipnet_hltvskins");
	register_native("ipnet_hltv_skin", "native_skin");
	set_native_filter("native_filter");
}

public native_filter(const name[], index, trap)
	return equal(name, "getWeaponSkinId") ? PLUGIN_HANDLED : PLUGIN_CONTINUE;

public native_skin(plugin, params)
{
	new model[96], key[108], n;
	get_string(1, model, charsmax(model));
	if (!g_p) return 0;
	if (!TrieGetCell(g_bodies, model, n)) return TrieKeyExists(g_p, model);
	formatex(key, charsmax(key), "%s#%d", model, max(0, get_param(2)) % n);
	return TrieKeyExists(g_p, key);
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
	log_amx("[hltvskins] %s: cam %d modele, %d adaugate, %d sarite", g_map, g_total, g_count, g_skipped);
}

public plugin_end() save_use();

save_use()
{
	new path[192], key[96], n;
	formatex(path, charsmax(path), "%s/use.txt", g_dir);
	new f = fopen(path, "wt");
	if (!f) return;
	new TrieIter:it = TrieIterCreate(g_use);
	while (!TrieIterEnded(it))
	{
		TrieIterGetKey(it, key, charsmax(key));
		if (TrieIterGetCell(it, n) && n > 0) fprintf(f, "%d ^"%s^"^n", n, key);
		TrieIterNext(it);
	}
	TrieIterDestroy(it);
	fclose(f);
}

count_use(const key[])
{
	new n;
	if (!TrieGetCell(g_use, key, n)) n = 0;
	TrieSetCell(g_use, key, n + 1);
}

// Fișierul p_ pentru ce are jucătorul în mână; count = numără folosirea
bool:hand_p(id, p[], len, bool:count)
{
	static vm[128], src[96], key[128];
	new n;
	pev(id, pev_viewmodel2, vm, charsmax(vm));
	if (!vm[0]) return false;
	if (TrieGetCell(g_bodies, vm, n))
	{
		formatex(key, charsmax(key), "%s#%d", vm, g_body[id] % n);
		if (count) count_use(key);
		if (TrieGetString(g_p, key, p, len)) return true;
	}
	if (!TrieGetString(g_src, vm, src, charsmax(src))) return false;
	if (count) count_use(src);
	return bool:TrieGetString(g_p, src, p, len);
}

public client_putinserver(id)
{
	g_lastV[id] = 0;
	g_lastW[id] = 0;
	g_lastB[id] = -1;
	g_body[id] = 0;
	g_next[id] = 0.0;
}

// Numărul din fișier al skinului ales de jucător la arma din mână
update_body(id)
{
	new skin = -1, weapon = get_user_weapon(id);
	if (weapon) skin = getWeaponSkinId(id, weapon);
	g_body[id] = (0 <= skin < ArraySize(g_idBody)) ? max(0, ArrayGetCell(g_idBody, skin)) : 0;
}

public fw_postthink(id)
{
	if (id < 1 || id > 32) return FMRES_IGNORED;
	new Float:now = get_gametime(), v = pev(id, pev_viewmodel), w = pev(id, pev_weaponmodel);
	if ((v != g_lastV[id] || now >= g_next[id]) && is_user_alive(id))
	{
		g_next[id] = now + 0.3;
		update_body(id);
	}
	new b = g_body[id];
	if (v == g_lastV[id] && w == g_lastW[id] && b == g_lastB[id]) return FMRES_IGNORED;
	new bool:changed = (v != g_lastV[id] || b != g_lastB[id]);
	g_lastV[id] = v;
	g_lastW[id] = w;
	g_lastB[id] = b;
	if (!is_user_alive(id)) return FMRES_IGNORED;

	static wm[128], p[128];
	if (!hand_p(id, p, charsmax(p), changed) || !get_pcvar_num(g_pOn)) return FMRES_IGNORED;
	pev(id, pev_weaponmodel2, wm, charsmax(wm));
	if (!wm[0] || contain(wm, "shield") != -1 || equal(wm, p)) return FMRES_IGNORED;
	set_pev(id, pev_weaponmodel2, p);
	g_lastW[id] = pev(id, pev_weaponmodel);
	return FMRES_IGNORED;
}

public cmd_status()
{
	new players[32], num, vm[128], wm[128], p[128], ok = 0, exact = 0;
	get_players(players, num, "ah");
	for (new i = 0; i < num; i++)
	{
		pev(players[i], pev_viewmodel2, vm, charsmax(vm));
		pev(players[i], pev_weaponmodel2, wm, charsmax(wm));
		if (hand_p(players[i], p, charsmax(p), false) && equal(p, wm))
		{
			ok++;
			if (!TrieKeyExists(g_bodies, vm) || contain(p, "/hltv/") != -1) exact++;
		}
		else server_print("[hltvskins] standard: %s#%d %s", vm, g_body[players[i]], wm);
	}
	save_use();
	server_print("[hltvskins] %s %s: vii %d, vizibili pe HLTV %d, exact ca pe server %d; sarite %d, modele %d+%d/512%s",
		VERSION, g_map, num, ok, exact, g_skipped, g_total, g_count, g_blocked ? ", blocat" : "");
	return PLUGIN_HANDLED;
}
