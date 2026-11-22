# JessFlix Cloud Sync v2 — Segurança, Compatibilidade entre Dispositivos, Migração e Rollback

## 1. Resumo da Auditoria do Firebase Atual (`jessflix-sync-60d42`)

Durante a auditoria do aplicativo de referência **JessFlix Fire TV (`v1.2.13+16`)** no projeto Firebase **`jessflix-sync-60d42`** (região `southamerica-east1`, plano Spark gratuito), foram identificados os seguintes fatos:

- O aplicativo Fire TV autentica via **Firebase Anonymous Auth** (`identitytoolkit.googleapis.com/v1/accounts:signUp` sem e-mail/senha) e grava/lê documentos no caminho:
  `sync_profiles/{syncId}`
- As regras atualmente publicadas em produção (`firestore.rules` do repositório Fire TV) permitem:
  ```rules
  match /sync_profiles/{syncId} {
    allow list, delete: if false;
    allow get, create, update: if isSignedIn() && isValidSyncId(syncId) && ...;
  }
  ```
- **Vulnerabilidade crítica de isolamento/controle de acesso:** `isSignedIn()` exige apenas `request.auth != null` (incluindo sessão anônima recém-criada por qualquer cliente). Como `syncId` é um SHA-256 determinístico computado no cliente a partir de dados da conta IPTV/M3U, **qualquer cliente autenticado anonimamente que conheça ou recalcule o `syncId` consegue ler (`get`) ou sobrescrever (`create`/`update`) o documento de outra conta sem prova criptográfica de posse.**
- Embora nenhuma senha IPTV seja gravada no documento `sync_profiles/{syncId}`, o risco de acesso cruzado ao histórico e adulteração exige endurecimento antes da adoção definitiva em três plataformas.

---

## 2. Arquitetura Proposta v2 (3 Dispositivos: Celular Android + Fire TV + Roku TV)

A nova arquitetura mantém custo **$0 no plano Spark gratuito** (apenas REST API HTTPS + Firebase Authentication E-mail/Senha gratuito + Firestore padrão em `southamerica-east1`):

1. **Identidade compartilhada verificável (`request.auth.uid`) sem login manual trabalhoso na TV:**
   - Um dispositivo gera um **Código de Pareamento de 100 bits** em **Crockford Base32** (`20` caracteres no formato `XXXX-XXXX-XXXX-XXXX-XXXX`, evitando `0/O` e `1/I/L`).
   - A partir do código normalizado, o cliente deriva deterministicamente via SHA-256 uma identidade Email/Senha técnica sintética para o **Firebase Auth Email/Password Provider** (`accounts:signUp` na criação do código; `accounts:signInWithPassword` nos outros dois dispositivos).
   - Roku TV, Fire TV e Celular Android entram na **mesma conta Firebase (`uid`)** usando apenas o código curto digitado uma única vez por dispositivo, sem enviar servidor Xtream, usuário ou senha ao Firebase.
2. **Isolamento estrito por proprietário autenticado e conta IPTV:**
   - Caminho v2: `/sync_users/{ownerUid}/accounts/{accountHash}`
   - `accountHash` = `SHA256("jessflix_sync_v2|" + lower(scopeKey) + "|" + lower(profileId))` (64 hex minúsculos). `scopeKey` já é um hash opaco local no Roku — **nenhuma URL de servidor, usuário ou senha sai do dispositivo**.
   - As regras propostas em `docs/firebase/firestore.rules.v2.proposed` exigem:
     - `request.auth != null`
     - `request.auth.token.firebase.sign_in_provider == 'password'`
     - `request.auth.uid == ownerUid`
     - `accountHash` válido de 64 hex minúsculos
     - Esquema fechado de campos: `schemaVersion (2)`, `updatedAtMs (int)`, `lastUid (== ownerUid)`, `devicePlatform ('roku'|'firetv'|'android')`, `itemsJson (string <= 60000 bytes)`.
     - `allow list: if false;` (enumeração de contas bloqueada).
3. **Formato de payload compatível com Fire TV v1.2.13 (`itemsJson`):**
   - Array JSON ordenado por recência (máximo **30 itens**, máximo **60 KB**):
   - Campos por item:
     `streamId`, `seriesId`, `type` (`"movie"` | `"series"`), `title`, `subtitle`, `coverUrl` (sanitizada), `pos`, `dur`, `time` (Unix ms), `containerExtension`, `categoryId`, `seasonNumber`, `episodeNum`, `manualResetAt`, `completed`.
4. **Resolução determinística de conflitos & fila offline:**
   - Regra de conclusão unificada: `remaining <= 45s` (para vídeos > 90s) ou `pos / dur >= 0.96`.
   - Ao concluir um episódio no Roku ou Fire TV, a série avança para o próximo episódio em `pos = 0`.
   - `manualResetAt` mais recente que o `updatedAtMs` do outro lado sempre zera e vence posições antigas.
   - Para séries, temporada/episódio mais avançado vence (salvo se houver reset manual posterior).
   - Em rede indisponível, o Roku mantém fila local limitada (máx. 20 pendências deduplicadas no Registry) e sincroniza automaticamente ao recuperar conectividade.

---

## 3. Plano de Migração em Produção (Manual — NUNCA automatizado por build)

> ⚠️ **AVISO:** Não execute `firebase deploy` automaticamente sem seguir as fases abaixo, pois os clientes Fire TV v1.2.13+16 e Android já instalados em produção ainda usam `/sync_profiles/{syncId}` enquanto não forem atualizados.

### Fase A — Habilitação segura no Console Firebase (`jessflix-sync-60d42`)
1. No Firebase Console -> **Authentication -> Sign-in method**, habilitar o provedor **Email/Password** (mantendo Anonymous Auth temporariamente ativo durante a janela de transição se clientes legados ainda precisarem dele).
2. Confirmar que nenhuma função paga (Cloud Functions / Blaze) está sendo ativada; Firestore e Auth Email/Password operam integralmente no plano Spark Free.

### Fase B — Janela de Transição Dual-Path (opcional até atualizar Fire TV & Android)
Caso deseje que Fire TV e Android legados continuem sincronizando enquanto são atualizados para o código de pareamento v2:
- Publicar temporariamente uma regra combinada contendo:
  - As regras novas `/sync_users/{ownerUid}/accounts/{accountHash}` (de `docs/firebase/firestore.rules.v2.proposed`).
  - E, apenas durante a transição, a coleção legada `/sync_profiles/{syncId}` marcada para descontinuação com TTL de migração curto.
- Atualizar os clientes Fire TV e Celular Android para lerem e gravarem no caminho v2 (`/sync_users/{ownerUid}/accounts/{accountHash}`) via Email/Password pairing.

### Fase C — Corte Definitivo (Publicação Integral das Regras v2)
1. Após confirmar que todos os 3 dispositivos (Celular Android, Fire TV, Roku TV) estão atualizados com o pareamento v2:
   - Copiar o conteúdo de `docs/firebase/firestore.rules.v2.proposed` para o projeto de regras do Firebase e executar `firebase deploy --only firestore:rules` manualmente no ambiente autorizado.
2. Opcionalmente desabilitar **Anonymous Auth** no Console Firebase se não houver outros recursos dependentes.
3. Validar nos testes do Rules Playground / emulador:
   - Usuário anônimo tentando acessar `/sync_users/...` -> `DENIED`.
   - Usuário autenticado com `uid_A` tentando acessar `/sync_users/uid_B/...` -> `DENIED`.
   - `list` em `/sync_users/.../accounts` -> `DENIED`.
   - Documento com campo extra (`serverUrl`, `password`) ou `itemsJson > 60000` -> `DENIED`.

---

## 4. Procedimento de Rollback Seguro

1. **Rollback imediato no Roku TV:** O aplicativo preserva integralmente a lista local (`jessflix_progress_v1` no Registry) de forma independente da nuvem. Caso a regra v2 ou o provedor Email/Password ainda não tenham sido ativados no Console Firebase, o Roku entra em fallback silencioso offline com mensagem amigável nas Configurações (`"Pareamento/regras Firebase v2 ainda pendentes no servidor..."`) sem perder progresso local nem travar a reprodução.
2. **Rollback no Console Firebase:** No Firebase Console -> **Firestore Database -> Rules -> Version History**, selecionar a revisão anterior publicada e clicar em **Restore** (ou reimplantar o backup local das regras de produção anteriores) sem afetar dados locais já gravados nos aparelhos.
3. **Rollback de versão do app Roku:** Reinstalar o pacote estável anterior preservado e homologado em `out/jessflix_roku_v2.0.2.zip` (`SHA-256: E0C5961187D0A037426BBC3477A91B05EFE7931C173AA2D690FCF8F19C7A5B3E`).
