# Feuille de route — fork maintenu de NimContracts

> Version : audit initial (2026-07-01). Branche : `fix/generic-proc-support` (HEAD `5da3390`).
> Toolchain de l'audit : Nim 2.2.10 (`/usr/local/nim`) + Nim 2.2.4 (via nimble).
> Consommateur réel de validation : `/home/lbartoletti/prog/perso/accuratesums` (utilise déjà `contracts` sous Nim 2.x).

## 1. Contexte et stratégie

- **Stratégie** : fork indépendant maintenu. Nouveau package nimble, bump de version, auteur/description mis à jour. Licence MIT et attribution d'origine (M. Kotwica) conservées.
- **Cible** : Nim 2.x prioritaire et testée en CI. Nim 1.6 best-effort si faible coût (à valider en Phase A). Abandon implicite de Nim 1.4.x (cf. issue #8, obsolete).
- **Backends** : C, C++, JS/wasm — tous pris en charge et testés en CI.
- **État amont** : dépôt `Udiknedormin/NimContracts` apparemment inactif (PR #22 ouverte depuis 2024-07, issues ouvertes depuis 2017). On avance en autonomie ; les correctifs pourront être proposés en PR amont si l'auteur réagit.
- **IMPORTANT** : il n'y a **pas de cassure Nim 2.x** — la bibliothèque est déjà utilisée sous Nim 2.x. L'enjeu est la **maintenance active, la résolution des issues et la garantie multi-backend**, pas la compatibilité Nim 2.x.

## 2. Triage de la PR #22

| Élément | Constat |
|---|---|
| PR #22 « fix issue #21 » (lilkeet, 2024-07-19) | 2 additions, 1 deletion. Ajoute `nnkFuncDef` dans `contextType.nim` (→ `EntityType.Procedure`) et dans `findCon.nim`. |
| Chevauchement avec le local | **Déjà résolu** sur la branche locale : commit `5da3390` « fix(contracts): support func (nnkFuncDef) in contractual macro » fait exactement la même chose + ajoute `tests/tfunc.nim` (4 tests, plus complet que la PR). |
| Décision | **Supplantée**. On garde la version locale (plus complète : tests de régression + gestion inline/générique). Action : commenter sur la PR #22 et l'issue #21 pour signaler la résolution côté fork, et proposer le commit `5da3390` en PR amont. |

## 3. Triage des issues ouvertes

| # | Titre | Âge | Catégorie | Repro | Impact | Priorité | Statut / Décision |
|---|---|---|---|---|---|---|---|
| 21 | Contractual pragma does not work with funcs | 2024-07 | bug | oui | user-facing | P0 | **Résolu** (commit `5da3390`). Clore. |
| 18 | Clarification: contracts in release mode | 2022-07 | bug/doc | — | doc | P1 | **Résolu** (PR #19 / `af2a299`, garde `not defined(release)` dans `ghostCode.nim`). Clore + vérifier cohérence doc. |
| 23 | Iterators broken / illformed AST | 2024-07 | bug | oui | user-facing | P1 | **Bug réel**. Handler `conIter.nim` émet un warning « buggy as for now » ; `development` liste un bug de code-gen itérateur. À corriger (Phase C). |
| 20 | Docs go missing when `body:` is added | 2023-08 | bug | oui | user-facing (docs) | P2 | **Bug réel**. Le doc comment est perdu quand `body:` est présent (transformation macro). À corriger (Phase D). |
| 14 | Defect messages: show runtime values | 2021-09 | enhancement | — | UX debug | P2 | Future. Améliorer `messages.nim`/`contractConds.nim` pour afficher les valeurs à l'exécution. |
| 16 | DrNim support | 2021-09 | enhancement | — | statique | P3 | Future, scope large. Hors périmètre immédiat. |
| 4 | Potential for static verification? | 2018-04 | enhancement/research | — | statique | P3 | Future, recherche. Hors périmètre immédiat. |
| 8 | Does not build with Nim 1.4.2 | 2021-02 | bug | — | obsolete | — | **Wontfix** pour 1.4.x (opérateur `!` déprécié). Vérifier juste 1.6 best-effort. Clore. |
| 1 | How to use it? | 2017-01 | support/doc | — | doc | P3 | README déjà exhaustif. Clore après nettoyage doc Phase D. |

**Bilan** : 2 issues déjà résolues (#21, #18), 2 bugs réels corrigeables (#23, #20), 3 enhancements futurs (#14, #16, #4), 1 obsolete (#8), 1 support (#1).

## 4. État multi-backend (audit Nim 2.2.10)

Tests utilisés : `tests/isqrt.nim`, `tests/tfunc.nim`. Source locale via `--path:.` (`nimble test`).

| Backend | Compile | Exécution | Constat |
|---|---|---|---|
| C | ✅ | ✅ vert | Référence. `nimble test` passe (isqrt + tfunc/func). |
| C++ | ✅ | non testé en exéc. | Compile avec warnings `-Warray-bounds` (seq indexing, faux positif Nim C++). À valider en exécution. |
| JS | ✅ | ⚠️ partiel | Compile, mais `isqrt.nim` « exact squares » **échoue** : `PostConditionDefect` sur `(result+1)*(result+1) > x`. Différence de précision flottante (`toBiggestFloat/sqrt/floor`) en JS. À investiguer (test vs code). |
| wasm | ❓ non testé | — | Backend wasm expérimental Nim (`nim c -d:wasm` via clang, ou `nim js` + emscripten). À valider en Phase A. |

### Warnings de compilation à nettoyer (tous backends)
- `delete(s, first..last)` déprécié → `contracts/contexts/contextType.nim:65`, `contracts/contexts/explain.nim:50,52`.
- Imports dupliqués → `strutils` dans `explain.nim:1`, `deepCopyPolyfill` dans `conProc.nim:6`.
- Symboles inutilisés → `newIdentNode` (`keywords.nim:63`), `ErrMsgBodyNotFound` (`messages.nim:10`), `macros` (`deepCopyPolyfill.nim:1`).
- Hint `DuplicateModuleImport` et `UnusedImport` (JS).

## 5. Zones sensibles (inventaire)

| Zone | Fichier(s) | Risque | Note |
|---|---|---|---|
| Dispatch AST | `contracts/contexts/handlers/findCon.nim` | moyen | Cœur du dispatch `findContract`. Toute nouvelle entité callable s'ajoute ici + `contextType.nim:entityType`. |
| Handler proc/func | `conProc.nim` | moyen | Gère `proc/func/converter/method`. Perte de doc comment (#20) vient d'ici. |
| Handler itérateur | `conIter.nim` | **haut** | `return2break`, `yield2yielded`, `yieldedVar` — transformation complexe, explicitement « buggy ». Cible de #23. |
| Handler boucle | `conLoop.nim` | moyen | Bug de code-gen boucle marqué DONE dans `development`. |
| Valeurs « old » (backtick) | `oldValueBinding.nim` | moyen | Mécanisme `` `old ``. Sensible au binding de variables. |
| deepCopy JS | `deepCopyPolyfill.nim` (+ `.js`) | moyen | Polyfill spécifique JS (pas de `deepCopy` natif). À valider pour wasm. |
| Définitions release/ghost | `features/ghostCode.nim` | bas | Garde `(not defined(release)) and compileOption("assertions")`. #18 résolu ici. |
| Diagnostics | `contexts/explain.nim` + flag `explainContracts` | bas | À étendre pour #14. |
| Defects | `declarations/exceptions.nim` | bas | Hiérarchie sous `Defect`. Stable. |

## 5b. Complétude DbC (Design by Contract)

Audit des concepts DbC canoniques (Hoare/Meyer, style Eiffel) vs ce que NimContracts implémente réellement (source : README sections *Context keywords*, *Other features*, *Object-Oriented Contracts*, *Exception awareness* + fichier `development`).

| Concept DbC canonique | Présent ? | Statut NimContracts |
|---|---|---|
| Préconditions (`require`) | ✅ | proc / loop / iter |
| Postconditions (`ensure`) | ✅ | proc / loop / iter |
| Invariants de boucle / itérateur | ✅ | loop / iter (`conLoop.nim`, `conIter.nim`) |
| Valeurs « old » / précédentes (backtick `` ` ``) | ✅ | `oldValueBinding.nim`, multi-backend (polyfill JS) |
| Quantificateurs (`forall` / `forsome`) | ✅ | `features/quantifiers.nim` |
| Contrats personnalisés (`promise`) | ✅ | `findCon.nim` → `CustomContractDefect` |
| `assume` (hypothèses, aucun code généré) / `ghost` | ✅ | `features/ghostCode.nim` |
| Contrôles runtime + messages d'erreur clairs | ✅ | `contractConds.nim` + defects (`Defect`) |
| Désactivation en release / assertions off | ✅ | `ghostCode.nim` (`not defined(release) and compileOption("assertions")`) |
| Génération de docs (contrats intégrés à la signature) | ✅ (bug #20) | `conProc.nim` (doc comment perdu avec `body:`) |
| **Invariants de type / objet** (invariant de classe) | ✅ | **Implémenté (Phase H)** — `invariant(T):` + auto-attach aux routines du bloc (`var T`→entrée+sortie, `T` valeur→entrée, retour `T`→sortie). **Héritage implémenté (Phase I)** : `object of Parent` conjoint l'invariant du parent (AND) + union des champs ; un sous-type sans invariant propre hérite. Limitation : matching par nom, même bloc. |
| **Règles d'héritage** (sous-type : affaiblir `require`, renforcer `ensure`) | ❌ | **Futur / manuel** — Nim n'a pas de liaison de routine hors `method` (fragile, peu utilisé). L'**héritage d'invariant** est résolu (Phase I) ; l'héritage de pre/post-conditions reste manuel. |
| **Contrats d'exception** (conditions de levée d'exception, `ensure`-on-throw) | ✅ | **Implémenté (Phase I)** — `throw(E): cond` : si `E` s'échappe, `cond` doit tenir (sinon `ExceptionContractDefect`), sinon `E` est re-levée. Wrap du body en `try/except` (une branche par clause, ordre = spécificité). `proc`/`func`/`method`/`converter`. Limitations : pas de `old`, pas d'itérateurs/boucles. |

**Bilan** : le cœur DbC (pre/post/invariants de boucle, old, quantificateurs, checks runtime, release, docs, **invariants de type**, **héritage d'invariant**, **contrats d'exception**) est **présent et fonctionnel**. Reste futur : l'héritage des pre/post-conditions (manuel, faible valeur en Nim).

**Décision de périmètre** :
- **Invariants de type/objet** → **résolu (Phase H)** : `invariant(T):` + auto-attach aux routines du bloc. Limitations documentées (matching par nom, même bloc).
- **Héritage d'invariant de type** → **résolu (Phase I)** : conjonction parent AND enfant, union des champs, héritage des sous-types sans invariant propre.
- **Contrats d'exception** → **résolu (Phase I)** : `throw(E): cond`, wrap `try/except`.
- **Héritage des pre/post-conditions** → laissé en futur / manuel (Nim n'a pas de liaison de routine hors `method` : fragile, faible valeur). Documenté.

### Décision incrémental vs réécriture (par sous-système)
- **conIter.nim (#23)** : **réécriture ciblée** du handler itérateur (transformation `yield`/`return`→`break` mal formée). Pas de réécriture globale : le moteur `contextHandle` reste.
- **conProc.nim (#20)** : **patch incrémental** — préserver le doc comment (et pragmas) lors de la transformation. Petit.
- **Reste du moteur** (`contextType`, `handleContext`, `contractConds`, `oldValueBinding`, `features`) : **conserver tel quel**. Pas de preuve d'un besoin de réécriture.
- **Nettoyage warnings** : **chirurgical**, fichier par fichier, sans changer la logique.
- Conclusion : **pas de réécriture globale**. Approche incrémentale par sous-système, conforme à CLAUDE.md (ne pas convertir `include`→`import`, ne pas casser l'API publique).

## 6. Matrice CI cible

Lignes = versions Nim, colonnes = backends. ✅ bloquant, 🟡 best-effort (signalé mais non bloquant), ⬜ hors périmètre.

| Nim \ Backend | C | C++ | JS | wasm |
|---|---|---|---|---|
| 2.x (stable, ex 2.2.x) | ✅ | ✅ | ✅ | ✅ |
| devel | 🟡 | 🟡 | 🟡 | 🟡 |
| 1.6.x | 🟡 | 🟡 | 🟡 | ⬜ |
| 1.4.x | ⬜ | ⬜ | ⬜ | ⬜ |

- **Bloquant** : Nim 2.x × {C, C++, JS, wasm}. Une régression ici bloque le merge.
- **Best-effort** : Nim devel et 1.6.x (échec signalé en CI, non bloquant — policy à confirmer).
- CI : matrice GitHub Actions (versions via `jiro4989/setup-nim-action`) × `nim c`/`nim cpp`/`nim js` (+ `nim c -d:wasm`). Exécuter les tests, pas seulement compiler.
- Tâche `nimble testRelease` à ajouter pour vérifier la compilation away en `-d:release` (cf. `tests/tfunc.nim`).

## 7. Plan d'exécution par phases

Chaque phase = 1 PR sur le fork, gate `/verify` (CI verte + `accuratesums` compile) entre phases.

### Phase A — Fork & socle CI (fondations)
- [ ] Déterminer le nom du fork + URL distante.
- [ ] Bump version (`contracts.nimble`), mettre à jour auteur/description, `requires "nim >= 2.0"` (garder note best-effort 1.6).
- [ ] README : statut « fork maintenu », lien, attribution, compat backends.
- [ ] CI matricielle (versions × backends) sur tests existants + `testRelease`.
- [ ] Smoke test : `accuratesums` compile et ses tests passent avec le fork.
- **Vérif** : CI verte sur Nim 2.x × {C, C++, JS, wasm} ; `accuratesums` OK.

### Phase B — Nettoyage warnings + clôture issues résolues
- [ ] Corriger `delete` déprécié (3 sites), imports dupliqués (2), symboles inutilisés (3). Chirurgical, sans changer la logique.
- [ ] Clore #21, #18 (commentaires + référence aux commits), #8 (wontfix 1.4.x).
- [ ] Vérifier cohérence doc release (#18) vs `ghostCode.nim`.
- **Vérif** : compilation sans warning sur C/C++/JS ; tests verts.

### Phase C — Issue #23 : itérateurs contractuels
- [ ] `/tdd` : reproduire l'illformed AST (#23) dans un test `tests/titer.nim` (RED).
- [ ] Réécriture ciblée de `conIter.nim` (transformation `yield`/`return`→`break`) jusqu'au GREEN.
- [ ] Retirer le warning « buggy » une fois stabilisé.
- [ ] Tester sur C, C++, JS.
- **Vérif** : `titer.nim` vert multi-backend ; pas de régression isqrt/tfunc.

### Phase D — Issue #20 : doc comment perdu avec `body:`
- [ ] `/tdd` : reproduire (#20) via `nim doc` sur un fixture (RED).
- [ ] Patch `conProc.nim` : préserver doc comment + pragmas lors de la transformation.
- [ ] Tester la génération de docs.
- **Vérif** : `nim doc` produit les docs pour les procs avec `body:`.

### Phase E — Backend JS : postconditions + body expression (résolu)
- Constat initial supposé : échec « exact squares » = précision flottante de `Math.sqrt`. **Faux** après investigation.
- Cause racine réelle : bug de codegen **Nim JS** (classe #11354 / #19270) — quand une routine a un `defer` qui référence `result` (comment NimContracts émet les postconditions) ET un body en expression (ex. `body: (T)(...)`), le backend JS n'assigne pas l'expression à `result` avant le `defer` ; la postcondition voit `result = 0`. Reproduit sans la macro. `try/finally` a le même défaut. Affecte procs/funcs/converter/method ; pas de `result` côté itérateurs.
- Correctif : `handleContext.nim` rend le result implicite explicite (`result = expr`) quand une postcondition est présente et la routine possède un `result`, uniquement pour des kinds d'expression non-ambigus (whitelist). Conservateur : statements et `result =` déjà explicites sont inchangés. En release (`ct.post == nil`), aucune transformation.
- **Vérif** : `isqrt.nim` vert en JS (6/6), `tfunc.nim` vert en JS/C++/C, release vert sur C/JS.

### Phase E2 — Old-value (`` `old ``) : bugs runtime multi-contexte (découvert en Phase C, résolu)
- Constat initial : sous `--mm:orc` (défaut Nim 2.x), le mécanisme d'old values repose sur `system.deepCopy` qui exige `--deepcopy:on` pour compiler. En plus de cette exigence de compilation, trois bugs runtime distincts ont été trouvés, affectant **tous les contextes** (proc, itérateur, boucle) et **tous les memory managers** (pas seulement orc) :
  1. **Proc — old value déclarée mais jamais assignée** (`handleContext.nim`) : `ct.olds` était calculé *après* `ct.handler()`. Or `conProc` ne transforme `var `x`: type(x)` en `let `x` = deepCopy(x)` que si `it.olds != nil` — donc la transformation ne se déclenchait jamais, l'old value restait à zéro, et la postcondition cassait même pour une routine correcte. **Tous backends, tous MM.** Correctif : préparer `ct.olds` *avant* `ct.handler()` (dans un `ghost do`).
  2. **Itérateur/boucle — old value non capturée sur JS** (`oldValueBinding.nim`) : `updateOldValues` utilisait la forme deux-arguments `deepCopy(name, value)` (une instruction). Le polyfill JS `__native_deepCopy(from, to)` ne peut pas muter un `var` primitif via la forme deux-arguments (les primitives JS sont pass-by-value), donc l'old value restait à zéro côté JS (violations non détectées). **JS seulement.** Correctif : forme un-argument `name = deepCopy(value)` (comme `conProc`), qui marche sur tous les backends.
  3. **Boucle — old value ne compile pas** (`conLoop.nim`) : les déclarations `var `...`: type(...)` et le flag `boundedYet` étaient placées dans `it.pre` ; `handle` wrappe `it.pre` comme précondition (`if not (pre): raise`), donc `not` s'appliquait à une déclaration `var` → erreur de type. **Tous backends.** Correctif : placer ces déclarations dans `it.head` (émises avant la boucle, non wrappées).
- Décision : **documenter l'exigence `--deepcopy:on`** (ajouté à la tâche `tests` du `contracts.nimble`) + **corriger les trois bugs runtime**. Pas de remplacement de `deepCopy` (le mécanisme existant est correct une fois les bugs fixés ; `deepCopy` reste nécessaire pour les types ref/seq).
- [x] Reproduire en TDD : `tests/toldvalue.nim` (proc postcondition), `tests/titer.nim` (itérateur `` `yielded` ``), `tests/tloop.nim` (boucle `` `b - a` ``).
- [x] Tester sur C/C++/JS (refc + orc+deepcopy). Tous verts, cas de violation inclus.
- **Vérif** : old values corrects sur C/C++/JS (orc avec `--deepcopy:on`, refc sans flag) pour proc/itérateur/boucle ; `nimble test` vert (6 fichiers) ; pas de régression isqrt/tfunc/tdoc.

### Phase F — Issue #14 : messages de défaut avec valeurs runtime (résolu)
- Constat (#14) : à la violation d'un contrat, seuls l'expression source et la ligne étaient affichées ; aucune valeur runtime, ce qui compliquait le debug (notamment des boucles).
- Correctif (`contractConds.nim`) : pour une condition qui est une **comparaison binaire au premier niveau** (`==`, `!=`, `<`, `<=`, `>`, `>=`, `in`, `notin`, `is`, `isnot`, `of`, éventuellement parenthésée), le message de défaut se voit ajouter les valeurs runtime des deux opérandes : ``broke 'result == `x` + 1' ... [result=5, `x` + 1=6]``.
  - Chaque opérande est évalué via ``when compiles($x): $x else: "<no $"`` : les types sans ``$`` n'empêchent pas la compilation (affichage ``<no $>``).
  - ``and``/``or`` et les clauses non-comparaison ne sont pas instrumentés : le côté fautif d'un ``and`` est ambigu, afficher des valeurs serait trompeur ; ces clauses gardent le message de base (qui lève toujours correctement).
  - Le mécanisme d'old values (`` `x` ``) reste compatible : les opérandes old-value sont affichés avec leur valeur capturée (ex. `` `x` + 1=6``).
- [x] TDD : `tests/tmsg.nim` (postcondition, précondition, invariant de boucle, type sans ``$``, clause non-comparaison).
- [x] Multi-backend : C, C++, JS (orc+deepcopy + refc) — 5/5 verts.
- **Vérif** : messages plus explicites avec valeurs runtime ; pas de régression (`nimble test` vert sur 7 fichiers, `explainContracts` et release inchangés).

### Phase F2 — Issue #14 « contexte » : compteur d'itération pour les invariants (résolu)
- Constat (#14, suite) : pour un invariant de boucle/itérateur violé, le message ne disait pas **à quelle itération/yield** la violation survenait — information cruciale pour debugger une boucle.
- Décision de design : aucun langage DbC (Eiffel, Ada, D) n'a de mot-clé dédié pour ce « contexte » ; on l'instrumente donc automatiquement (compteur auto, pas de nouveau mot-clé), conformément à la règle utilisateur « s'il y a un mot-clé on l'utilise, sinon un compteur auto ».
- Correctif (`contractConds.nim`) : nouveau paramètre optionnel `ctxMsg` sur `contractInstance` — chaîne runtime annexée au message de défaut. Helpers `iterCounterDecl`/`getCounterSym`/`incCounter`/`counterCtxMsg` produisent un `var contractIterN = 0` (gensym), un `inc(counter)` et la chaîne `" (iteration=" & $counter & ")"`.
- Câblage : `conLoop.nim` déclare le compteur dans `it.head` (avant la boucle) et l'incrémente + vérifie l'invariant dans `it.impl` (le `body:`, donc check en fin d'itération) ; `conIter.nim` déclare le compteur dans `decls` et l'incrémente avant l'invariant via `yield2yielded` (check par yield). Les procs pre/post et `promise` ne reçoivent pas de `ctxMsg` (exécutés une fois, pas de contexte d'itération).
- [x] TDD : `tests/tmsg.nim` (suite « #14 context » : 4 tests — boucle 1re itération / itération N, itérateur par yield, valeurs + compteur alongside).
- [x] Multi-backend : C, C++, JS (orc+deepcopy) + refc — tous verts.
- **Vérif** : `iteration=N` apparaît dans le message d'invariant violé ; pas de régression (`nimble test` vert sur 7 fichiers, `explainContracts` et release inchangés).

### Phase G (future, hors périmètre immédiat) — #16 DrNim, #4 static verification
- Recherche / design séparé. Pas dans ce cycle.

### Phase H — Invariants de type / objet (résolu)
- Constat : lacune DbC la plus centrale — l'auteur l'avait planifiée (`development` TODO « add type invariants » + README *Object-Oriented Contracts* « New context `type` is planned »). L'architecture (sections = enfants du `StmtList` de l'entité) n'hébergeait pas de section dans un `type ... = object`.
- Décision de design (validée avec l'utilisateur, expert DbC) :
  - **Syntaxe** : `invariant(T): <expr sur champs de T>` — call top-level dans le bloc `contractual`, après la déclaration de type. Se parse en `Call[Ident "invariant", Ident "T", StmtList[...]]`, réutilise le parser de sections (sections = `nnkCall`). L'architecture n'a pas besoin d'être contournée.
  - **Sémantique** : auto-attach dans le bloc. Les routines du MÊME bloc `contractual` dont la signature touche `T` reçoivent les checks automatiquement : `var T` → entrée + sortie (defer) ; `T` valeur → entrée seulement ; retour `T` → sortie (defer) sur `result` (constructeurs). Style Eiffel, conforme à la roadmap.
- Correctif :
  - `contractual` macro : pre-scan du bloc (`collectTypeInvariants`/`stripTypeInvariantCalls` dans `conType.nim`) — apparie `type T = object` (extraction des champs via `ObjectTy.RecList`) et `invariant(T):` (body), bâtit une `Table[string, TypeInvariant]`, retire les calls `invariant(T):` du bloc (sinon `invariant` non défini hors macro). La map est threadée à `findContract` puis capturée par closure dans `conProc`.
  - `conProc.nim` : dérive des conditions d'invariant des `FormalParams` (type de retour + chaque paramètre), réécrit les champs de l'invariant en `self.<champ>` via `rewriteFields` (walker AST — réécrit les idents-champs, pas le sélecteur d'un `DotExpr`), place les conds dans `it.typeInvEntry`/`it.typeInvExit`.
  - `handleContext.nim` : émet `typeInvEntry` (après pre) et `typeInvExit` (defer, après post), ghost-gatés (compilent away en release). Étend le déclencheur de `explicitResultBody` (fix JS #11354/#19270 de Phase E) à `ct.typeInvExit != nil` : un func retournant `T` avec body expression et un defer d'invariant sur `result` laissait `result` non assigné sur JS.
  - `InvariantDefect` ajouté à `exceptions.nim` (sous-type de `ContractDefect`).
- Matching par nom (string) : alias/génériques non supportés ; type et routines doivent être dans le même bloc `contractual` (limitation documentée).
- [x] TDD : `tests/ttypeinv.nim` (9 tests — constructeur respecté/violé, func retournant T, mutateur `var T` respecté/violé en sortie/violé à l'entrée, value-param `T` respecté/violé à l'entrée).
- [x] Multi-backend : C, C++, JS (orc+deepcopy) + refc — tous verts.
- [x] Smoke test : `accuratesums` compile et ses tests de préconditions passent avec le fork local.
- **Vérif** : `ttypeinv.nim` vert multi-backend ; `nimble test` vert sur 8 fichiers ; `explainContracts` et release inchangés ; `accuratesums` OK ; pas de régression.

### Phase I — Héritage d'invariant de type + Contrats d'exception (résolu)
- Constat : deux concepts DbC canoniques restaient futurs (roadmap §5b, README *Object-Oriented Contracts* + *Exception awareness*) : (a) les règles d'héritage — un sous-type hérite l'invariant de son parent (conjonction) ; (b) les contrats d'exception — une condition qui doit tenir si une exception s'échappe.
- Décision de périmètre (validée avec l'utilisateur, expert DbC) : **héritage d'invariant + contrats d'exception**. L'héritage des pre/post-conditions (require affaibli par OR, ensure renforcé par AND) est **laissé manuel/futur** : Nim n'a pas de liaison de routine hors `method` (fragile, faible valeur). Documenté.
- **Partie A — Héritage d'invariant** (`conType.nim`) : `collectTypeInvariants` étendu — extraction du parent via `ObjectTy[1] = nnkOfInherit` (`parentTypeOf`), map `parentOf`, walk de la chaîne `T -> Parent -> …` root-first (`effectiveInvariant`) : `body = parent.body AND child.body` (conjunction), `fields = union`. `invs[T]` peuplé pour tout type à invariant-effectif non-nil **y compris les sous-types sans invariant propre** (ils héritent). `conProc.nim` inchangé (match déjà par nom, `rewriteFields` réécrit la union des champs). Multi-niveau accumule. Limite conservée : matching par nom, même bloc `contractual`.
- **Partie B — Contrats d'exception `throw(E): cond`** (`conExc.nim` nouveau, câblé dans `conProc.nim`/`handleContext.nim`/`findCon.nim`) :
  - `throw` n'est **pas** un mot-clé de section (plusieurs clauses possibles, `throw` non ajouté au `Keyword` enum) ; reconnu par `isThrowCall`, pre-scanné + retiré du body avant `checkContractual` (même approche que `invariant(T):`).
  - `conProc` collecte/retire les `throw` avant le handler, stocke `it.throws`. `handle` wrappe le body en `try/except` (une branche par clause, ghost-gaté → compile away en release) : si `E` s'échappe, `contractInstance(ExceptionContractDefect, conds, ctxMsg=" (on throw of E)")` vérifie `cond` ; si faux → `ExceptionContractDefect` (remplace `E`), sinon `raise` (re-raise de `E`). Étend le déclencheur `explicitResultBody` à `or ct.throws.len > 0` (fix JS #11354/#19270 pour func/proc retournant une valeur avec body expression + `throw`). Forward decl de `wrapThrows` dans `handleContext.nim` (include order). `findCon.nim` : `error` clair si `throw` hors routine.
  - Sémantique : `cond` évalué dans le handler `except` (params/locaux/`result` in scope, état au moment du catch). Branches matched comme un `try/except` natif → un sous-type est attrapé par la première clause ancêtre (ex. `KeyError` <: `ValueError` en Nim) — ordre à organiser du plus spécifique au moins spécifique. `old` non supporté en v1 (limitation, documenté). `throw` sur proc/func/method/converter seulement (itérateurs/boucles exclus : body déjà transformé).
  - `ExceptionContractDefect` ajouté à `exceptions.nim` (sous-type de `ContractDefect`).
- [x] TDD : `tests/ttypeinh.nim` (12 tests — héritage simple, sous-type sans invariant, multi-niveau, entrée/sortie, constructeur), `tests/tthrow.nim` (11 tests — cond vraie/fausse, état `var` au raise, multi-branches, exception non couverte, message+valeurs runtime, expr body, func, method).
- [x] Multi-backend : C, C++, JS (orc+deepcopy) + refc — tous verts pour `ttypeinh.nim` et `tthrow.nim`.
- [x] Release : `throw` compile away (`nim c -d:release tests/tthrow.nim`). `explainContracts` : pas de crash.
- [x] Smoke test : `accuratesums` compile et ses tests (EFT) passent avec le fork local (pas de régression API publique).
- **Vérif** : `ttypeinh.nim` + `tthrow.nim` verts multi-backend ; `nimble test` vert sur 10 fichiers ; `explainContracts` et release inchangés ; `accuratesums` OK ; pas de régression.

## 8. Critères d'acceptation globaux
- `nimble test` vert ; CI verte sur Nim 2.x × {C, C++, JS, wasm}.
- `accuratesums` compile et ses tests passent avec le fork (smoke test réel).
- Chaque issue P0/P1 (#23, #20) traitée a un test de non-régression multi-backend.
- Aucune régression sur Nim 1.6 (best-effort, sinon documenté).
- Compilation sans warning sur les backends prioritaires.
- API publique inchangée (`contractual`/`require`/`ensure`/`invariant`/`promise`).
- `docs/ROADMAP.md` tenue à jour (cases cochées au fil des phases).

## 9. Hors périmètre (explicitement)
- Pas de réécriture globale du moteur de macros.
- Pas de conversion des `include` en `import` (l'architecture en dépend — cf. CLAUDE.md).
- Pas de nouvelle fonctionnalité au-delà des issues triées sans demande.
- Pas de suppression de code mort préexistant non lié (signalement seulement).
- Pas de support Nim 1.4.x.

## 10. Vers SPARK — frame, terminaison, cas, preuve

> Ajout 2026-07-02. Objectif : rapprocher le **langage de contrats** de NimContracts
> d'Ada/SPARK. Positionnement honnête : NimContracts couvre déjà ~70 % du langage
> de contrats SPARK (cf. §5b). Le gap est double : (1) les **contrats de flux/frame**
> (Global/Depends, Contract_Cases, Loop_Variant) — faisables comme macros Nim ; et
> (2) la **preuve statique** (GNATprove) — moonshot. On sépare l'atteignable de l'irréaliste.

### 10.1 Cartographie SPARK vs NimContracts

| Ada/SPARK | NimContracts | Statut |
|---|---|---|
| `Pre` / `Post` | `require` / `ensure` | ✅ |
| `'Old` | `` `old` `` (backtick) | ✅ |
| `Type_Invariant` (+ héritage) | `invariant(T)` (+ Phase I) | ✅ |
| `Loop_Invariant` | `invariant` (boucles) | ✅ |
| `Exceptional_Cases` | `throw(E): cond` | ✅ (Phase I) |
| `Assert` / `Assume` | `promise` / `assume` | ⚠️ à unifier |
| `Global` (frame In/Out/InOut) — **écritures** | `modifies:` | ✅ (Phase J v1) |
| `Global` — **lectures** (`reads:`) | — | ❌ différé (résolution de symboles) |
| `Depends` | — | ❌ futur |
| `Loop_Variant` (terminaison) | `variant:` | ✅ (Phase M) |
| `Contract_Cases` | `cases:` | ✅ (Phase L) |
| `Ghost` entities | `ghostCode.nim` (discipline Phase N) | ✅ |
| Preuve du pauvre (const-fold) | `-d:contractsProve` (Phase O) | ✅ (v1) |
| **Preuve statique (GNATprove)** | runtime only | ❌ Phase P (moonshot) |

### 10.2 Phases

#### Phase J — Frame conditions `modifies:` (résolu, v1)
- **Décision de scope (honnête)** : v1 implémente la frame d'**écriture** uniquement.
  `modifies:` liste les variables globales qu'une routine peut assigner ; la macro
  vérifie **à la compilation** (walk AST du `body:`) qu'aucune autre globale n'est
  écrite (affectation simple `=`, par champ `g.f`, par index `g[i]`, ou augurée
  `g += …`). Sound : seule une variable est assignable, et une variable qui n'est
  ni paramètre, ni locale, ni `result` est nécessairement une globale.
- **`reads:` différé** : un ident référencé peut être une globale, une routine, un
  type, une const ou un enum ; une macro sur AST `untyped` n'a pas de résolution de
  symboles pour les distinguer → un check de lecture flaggerait `len`, `echo`, etc.
  comme lectures non listées (faux positifs). Nécessite de l'info sémantique non
  disponible en macro ; tracé comme futur.
- **Opt-in** : une routine sans clause `modifies:` n'est pas vérifiée (rétrocompatible).
  **Appels non analysés** en v1 : un appel peut muter une globale non listée et la
  frame ne le verra pas — pour borner totalement les effets, l'appelé doit lui-même
  être contracté (composition de contrats = futur). Limitation documentée.
- Implémentation : `contracts/contexts/handlers/conFrame.nim` (nouveau, `include`
  dans `handlers.nim`) ; `conProc.nim` pre-scanne/retire `modifies:` avant
  `contextHandle` (même approche que `throw`/invariants de type) puis lance
  `checkModifies` (compile-time `error`). Pas de runtime, pas de nouveau mot-clé
  de section, pas de nouveau defect — compile away en release.
- [x] TDD : `tests/tframe.nim` (runtime — écritures listées tournent, var param
  inscriptible, locals/result libres), `tests/tnegative.nim` (compile-time — écriture
  non listée simple/augmentée rejetée, écritures listées compilent, absence de clause
  = non vérifié).
- [x] Multi-backend : C, C++, JS (tframe) + release compiles away.
- [x] Smoke test : `accuratesums` compile et ses tests passent (pas de régression API).
- **Vérif** : `nimble test` vert sur 13 fichiers ; pas de régression.

#### Phase M — `Loop_Variant` (terminaison) (résolu, v1)
- `variant: <exprEntier>` dans une boucle : doit décroître strictement et rester
  ≥ 0 à chaque itération (check runtime, lève `LoopVariantDefect`). SPARK prouve
  la terminaison ; on en a la version runtime.
- Sémantique v1 : la valeur précédente est portée entre itérations via
  ``prevVariant`` (déclaré avant la boucle) + un flag ``havePrevVariant`` (la 1re
  itération n'a pas de prédécesseur, donc le check de décroissance ne s'applique
  qu'à partir de la 2e ; la non-négativité est contrôlée à chaque itération). Le
  variant est réévalué à chaque itération → doit être **pur**. **Typage v1** : le
  variant doit être une expression **`int`** (``prevVariant`` est typé ``int``) ;
  étendre à `int64`/ranges = futur.
- Implémentation : `keyVariant` ajouté au `Keyword` enum (section légitime des
  boucles, comme `invariant`) + `ContractKeywordsIter`/`Normal` (rejeté sur procs
  par `checkContractual`) ; `LoopVariantDefect` (exceptions.nim) ; `conLoop.nim`
  refactoré (compteur d'itération partagé invariant/variant) + émet le check
  (gensym prev/cur, ``counterCtxMsg`` pour le n° d'itération dans le message).
- **Note release** : comme l'invariant de boucle (constaté en Phase F2), le check de
  variant **reste en release** (le machinisme ghost-gate ne couvre que les
  sections pre/post/invariant de type des procs ; les checks de boucle sont émis
  dans le corps). Comportement **cohérent avec l'invariant de boucle** ; les
  contrats de proc compilent away en release. (Ghost-gater les checks de boucle =
  fix transverse futur.)
- [x] TDD : `tests/tvariant.nim` (runtime — décroît ok, for-loop sur var de
  boucle, constant/increasing/negative → `LoopVariantDefect`, invariant+variant
  coexistent, message), `tests/tnegative.nim` (compile-time — variant sur proc
  rejeté, variant multi-expression rejeté).
- [x] Multi-backend : C, C++, JS (tvariant) + release (comportement identique).
- [x] Smoke test : `accuratesums` compile et ses tests passent (pas de régression
  — refactor conLoop n'a pas cassé tloop/titer).
- **Vérif** : `nimble test` vert sur 14 fichiers ; pas de régression.

#### Phase L — `Contract_Cases` (résolu, v1)
- `cases:` déclare un ensemble de cas ``(garde) => ensure: <cond>`` : une
  postcondition branchée sur les gardes. SPARK prouve disjointness/completeness
  statiquement ; NimContracts vérifie au runtime qu'**exactement une** garde
  tient (sinon `ContractCaseDefect` — zéro = completeness, >1 = disjointness),
  puis l'``ensure`` du cas applicable (sinon `PostConditionDefect`). Les gardes
  et ``ensure`` peuvent référencer ``old``, ``result`` et les paramètres
  (évalués à la sortie, defer comme un ``ensure`` simple). Compile away en
  release. Syntaxe :
  ``cases: (x == 0): ensure: result == 0; (x > 0): ensure: result == x - 1``.
- **v1** : ``cases`` est une section proc (procs/funcs/methods/converter),
  pré-scannée/retirée comme ``throw``/``modifies`` (``cases`` n'est pas un
  mot-clé de section). Le corps de chaque cas doit être une unique section
  ``ensure:``. Limitation connue (préexistante, non introduite par la Phase L) :
  un corps de routine en *expression if* (``body: if c: a else: b``) non réécrit
  par ``explicitResultBody`` sur le backend JS — ``nnkIfStmt`` n'est pas dans
  ``ExprResultKinds`` ; utiliser ``result = if c: a else: b`` (affectation
  explicite) comme pour un ``ensure`` simple.
- **Impl** : ``handlers/conCases.nim`` (``isCasesCall``/``collectCases``/
  ``stripCases``/``buildCasesCheck``), ``ContractCaseDefect`` dans
  ``exceptions.nim``, champ ``Context.cases``, olds fusionnés dans ``conProc``
  (avant la réécriture var→let), defer de sortie bundle post+cas dans
  ``handle``.
- **Vérif** : `tests/tcases.nim` (6 runtime — cas tient, ensure échoue, aucun
  cas, gardes chevauchantes, ``old``, coexistence avec ``ensure``) ;
  ``tests/tnegative.nim`` (``cases`` sur boucle rejeté, cas sans ``ensure:``
  rejeté, forme valide compile). Multi-backend C/C++/JS (orc+deepcopy) + refc,
  release compile away, ``explainContracts`` sans crash, smoke `accuratesums`.

#### Phase K — `depends: y => x` — différée (même mur que `reads:`)
- Relation bipartite entrées→sorties, plus fine que la frame. **Différée** : un
  check `depends:` exact doit, pour chaque sortie, déterminer de quels *intrants*
  (lectures globales + paramètres) elle dépend — ce qui exige de distinguer un
  ident référencé qui est une lecture globale d'un appel de routine / type /
  const / enum. C'est exactement le mur de résolution de symboles qui a fait
  différer `reads:` en Phase J (une macro sur AST `untyped` n'a pas cette info
  sémantique). Une version sur-approximée flaggerait `f`, `len`, `echo` comme
  dépendances non déclarées (faux positifs inutilisables) ; une version
  sous-approximée manquerait de vraies dépendances (faux négatifs, non-sound).
  Cohérent avec la décision Phase J : on ne livre pas un check cassé. À revoir
  si on obtient de l'info sémantique (macros `typed`, ou un pont vers la
  table de symboles). Priorité basse.

#### Phase N — Discipline ghost — résolu, v1
- Formaliser `ghost var`/`ghost proc` : utilisables only dans les contrats et autre
  ghost code, interdits dans le body réel, compilés away en release, rejet macro s'ils
  fuitent hors contrats. Prérequis pour toute preuve future. Étend `ghostCode.nim`.
- **Implémentation (v1)** : `collectGhostSyms` parcourt le bloc `contractual` et
  collecte les noms déclarés dans tout `ghost:` (var/let/const, proc/func/converter/
  method/iterator/template, type), à toute profondeur (y compris un `ghost:` imbriqué
  dans un body). `checkGhostLeaks` parcourt chaque routine : les appels de section de
  contrat (`require`/`ensure`/`invariant`/`variant`/`promise`/`cases`/`throw`/
  `modifies`) et les blocs `ghost:` sont des sites de référence ghost légitimes
  (skippés) ; la section `body:` (et tout statement réel non contractuel, p.ex. une
  proc sans `body:`) est scannée via `scanRealBody` qui rejette tout ident dans
  `ghostSyms`, en skippant les blocs `ghost:` imbriqués et les routines imbriquées
  (chacune vérifiée séparément). Rejet macro-time → uniforme debug ET release (le
  rejet compile-time ne dépend pas du mode). Câblé dans le macro `contractual`
  (`findCon.nim`) après `stripTypeInvariantCalls`, avant `findContract` (pattern
  pre-scan, comme les invariants de type). Aucune nouvelle exception (les fuites
  ghost sont des erreurs de compilation, pas des défauts runtime).
- **Limitations documentées** : (1) les déclarations `ghost:` hors du bloc
  `contractual` (siblings module-level) ne sont pas visibles par le macro → non
  disciplinées (le macro ne voit que son propre bloc) ; pour la discipline, déclarer
  les ghost dans le bloc. (2) Matching par nom : un local du body qui shadow un nom
  ghost est flaggé comme fuite (sur-approx conservatrice) — ne pas shadower les noms
  ghost. (3) Les statements top-level non-ghost/non-routine du bloc (p.ex. un `var`
  module-level référençant un ghost) sont scannés par `scanRealBody` (donc couverts).
- **Vérification** : `tests/tghost.nim` (positifs multi-backend C/C++/JS orc+deepcopy
  + refc) ; `tests/tnegative.nim` suite « Phase N » (rejet d'une ghost var et d'un
  ghost proc dans le body, no-over-rejection du cas positif). `nimble test` vert.
  Release : snippet leak-free compile away ; snippet avec fuite rejeté en release
  aussi (rejet macro uniforme). `explainContracts` sans crash.

#### Phase O — « Preuve du pauvre » : folding des conditions constantes — résolu, v1
- Si une condition `require`/`ensure` est entièrement constante, la `const`-folder ;
  fausse prouvable → `error` compile-time ; vraie prouvable → droppée. Pas de solveur,
  juste le const-folding de Nim. Gated `-d:contractsProve`. Effort bas-moyen.
- **Implémentation (v1)** : `contractInstance` (`contractConds.nim`) branche sur
  `defined(contractsProve)`. En mode prove, chaque condition est emballée par
  `buildProveTriage` qui émet :
  `when compiles(foldToBool(cond)): when not foldToBool(cond): static:
  doAssert(false, "provably false contract: <cond>") (else: rien — prouvable vraie,
  check runtime droppé) else: if not(cond): raise (non-constante → check runtime)`.
  `foldToBool(cond: static[bool])` (template interne, `ghostCode.nim`, non exporté,
  référencé via `bindSym`) force Nim à const-folder `cond` ; `compiles(foldToBool(cond))`
  détecte la constance, `foldToBool(cond)` relit la valeur. Uniforme pour tout type de
  contrat (pre/post/invariant/cases/throw/promise) car tout passe par `contractInstance`.
  Le triage est assertion-lived (emballé dans le `ghost` des callers) → actif en debug,
  compile away en release (comme tout contrat). Aucune nouvelle exception (la preuve
  faux → compile error `AssertionDefect` avec message, pas un défaut runtime).
- **Limitations documentées** : (1) Pas de solveur — seule une condition *entièrement*
  constante est prouvée ; toute dépendance runtime retombe sur le check runtime (grâce
  au triage, pas d'erreur bruyante). (2) Le mode prove n'agit qu'en debug (les contrats
  disparaissent en release) ; `-d:release -d:contractsProve` = pas de prove (cohérent).
  (3) Une condition constante non-bool mal formée retombe sur runtime (edge ; les
  contrats sont booléens). (4) Pas d'analyse de boucles/variant au-delà du check runtime
  existant (la « preuve » est strictement le const-folding Nim).
- **Vérification** : `tests/tprove.nim` (comportement prove OFF, multi-backend
  C/C++/JS orc+deepcopy + refc, dans `nimble test`) ; `tests/tnegative.nim` suite
  « Phase O » (compilation avec `-d:contractsProve` : provably-false → erreur compile
  avec « provably false », provably-true → compile (droppé), non-constante → compile
  (runtime fallback), prove OFF → compile (runtime)). `nimble test` vert (prove OFF par
  défaut = aucun changement de comportement). Release : tprove compile away ;
  release+prove = pas de prove (ghost-wrappé). `explainContracts` sans crash.

#### Phase P — Émission de VC pour un fragment décidable — moonshot, différé (décision)
- Mode `--contracts:prove` émettant du SMT-LIB / Why3 pour les funcs pures (pas de
  heap, pas d'I/O, boucles avec variant) sur entiers/booléens, déchargées par
  Z3/Alt-Ergo. Démarrer absurdement étroit (arithmétique linéaire sur `int`).
- **Honnêtement** : sous-projet de recherche multi-années ; Nim (refs, GC, macros)
  rend les VCs durs. À envisager seulement comme piste long-terme, idéalement en
  s'appuyant sur un pont Nim→SMT existant plutôt qu'en reconstruisant un VC-generator.
  Ne pas le vendre comme objectif ferme.
- **Décision (session 2026-07)** : **différé**. Phase P est d'une nature différente
  des phases L/N/O (des fonctionnalités DbC tractables livrables en v1) : c'est de la
  recherche en vérification déductive, nécessitant un solveur SMT externe et une
  émission de VC sound pour un langage à GC/refs. Livrer un stub de VC-generator
  serait spéculatif et non-sound (anti-principe de simplicité). On laisse la piste
  documentée comme long-terme ; la parité de *langage* de contrat SPARK (J→N) et la
  « preuve du pauvre » (Phase O, const-folding) couvrent l'atteignable. Le reste du
  travail de parité DbC est considéré comme terminé pour cette itération.

### 10.3 Trade-offs (à afficher, ne pas mentir sur la cible)
1. **Ne pas chasser la preuve complète SPARK comme horizon fermé.** Le vrai gains
   atteignable est la **parité du langage de contrats** (J→N) : les 80 % qui donnent
   une histoire crédible « DbC Nim à saveur SPARK ». La preuve (P) est un autre métier.
2. **Phase J d'abord.** Frame conditions = feature SPARK la plus rentable : elle
   permet la preuve *et* se paie comme doc/analyse sans aucun outil. Tout le reste
   se construit dessus.
3. **Positionnement défendable** : « runtime DbC + frame checks statiques » — niche
   honnête entre Eiffel (runtime pur) et SPARK (preuve complète). C'est le message à
   porter plutôt que « on devient SPARK ».

### 10.4 Bonnes pratiques transverses (héritées du projet)
- Defects, pas Exceptions (philosophie SPARK : une violation de contrat est un bug).
- Tout macro-time, aucun module runtime, architecture `include` conservée.
- Chaque phase : TDD sous `tests/`, multi-backend C/C++/JS, compile away en release,
  diagnostics `explainContracts`, smoke test `accuratesums`.
- Documenter le mapping SPARK dans README au fil des phases livrées.