# Faxina

App de barra de menu para macOS, em Swift/SwiftUI, que mostra memória e disco e faz limpeza rápida de caches e liberação de memória. A partir da 1.1 também inclui o comando `faxina`, com as mesmas medições e as mesmas regras de limpeza, para usar no terminal ou em agentes.

## O que faz

- **CPU, bateria e gráficos** (ideias do Stats): uso de CPU (usuário/sistema) e bateria (carga, carregando, tempo restante; só em Mac com bateria), com gráfico pequeno dos últimos ~3 minutos de CPU e memória.
- **Memória e disco**: uso de RAM (mesma conta do Monitor de Atividade), pressão de memória, swap e espaço livre. O ícone vira ⚠️ quando a pressão fica crítica ou o disco cai abaixo de 10 GB.
- **Limpeza rápida** das categorias marcadas, com o tamanho de cada uma antes (pede confirmação mostrando o total e as categorias):
  - Caches de apps (`~/Library/Caches`, sem Apple e iCloud)
  - Caches de dev (npm, yarn, bun, uv, pip, Gradle, Cargo, `brew cleanup`)
  - Xcode e simuladores
  - Logs
  - Docker (build cache e imagens que nenhum container usa; volumes nunca, porque guardam dados de banco)
  - Versões antigas de ferramentas que se atualizam sozinhas (Codex, cursor-agent), mantendo a versão em uso e qualquer uma que esteja rodando
  - Temporários do Claude Code (`/private/tmp/claude-<uid>`): só sessões sem processo aberto e sem mexer há 24 h
  - Modelos e navegadores baixados (Hugging Face, Playwright), desmarcado por padrão
  - Lixeira, desmarcado por padrão
  - Fila de limpeza do macOS (`/private/var/dirs_cleaner`), desmarcado por padrão. É onde o sistema põe temporários antigos para apagar; quando a limpeza automática trava, ela pode passar de 100 GB. Só root lê, então o tamanho não aparece e o macOS pede a senha.
- **Liberar RAM**: roda o `purge` (pede a senha de administrador), que tira o cache de arquivos da RAM.
- **Quem está usando a memória**: processos agrupados por app, com botão para fechar (pede confirmação).
  Dá para alternar a lista entre **Memória** e **CPU** (ordena por quem usa mais processador).
- Opções: mostrar o % da RAM e/ou da CPU na barra, avisos do macOS quando a memória fica crítica ou o disco quase acaba (desligado por padrão; pede permissão de notificação) e abrir ao iniciar o Mac.

## Segurança

Só apaga o *conteúdo* das pastas do catálogo, sempre dentro da pasta do usuário. As exceções têm regra própria e estreita: sessões do Claude Code só no formato `<raiz>/<projeto>/<uuid>`, do próprio usuário e sem links simbólicos; a fila do macOS só pelo `rm` com senha de administrador. Nunca toca em Documentos, Mesa, Downloads, iCloud, Application Support, Containers, Preferences, `.ssh`, `.aws`, `.claude`, `.config`, e não segue links simbólicos.


## CLI

O comando `faxina` reutiliza o mesmo núcleo do app (`FaxinaCore`). A saída `--json` é estável e pensada para agentes.

```bash
faxina status                 # CPU, memória, disco e bateria
faxina status --json
faxina top                    # processos que mais usam memória
faxina top --sort cpu -n 15
faxina clean --dry-run        # só mede; não apaga nada (também é o padrão de `faxina clean`)
faxina clean --yes            # executa a limpeza das categorias padrão
faxina clean --all --dry-run  # inclui lixeira, downloads e a fila do macOS
faxina ram                    # libera o cache de arquivos da RAM (pede senha de administrador)
faxina --help
faxina --version
```

`faxina clean` **nunca apaga nada sem `--yes`**. Sem essa flag, ou com `--dry-run`, só lista o tamanho de cada categoria. As regras de segurança são as mesmas do app: só o conteúdo das pastas do catálogo, sempre dentro da pasta do usuário, sem seguir links simbólicos, e sem tocar em Documentos, Mesa, Downloads, iCloud, Application Support, chaves, `.ssh`, `.aws`, `.claude` ou `.config`.

Instalação do CLI (além do app):

```bash
./scripts/build-app.sh --install      # app em /Applications e CLI em /opt/homebrew/bin/faxina
./scripts/build-app.sh --install-cli  # só o comando
```

Se `/opt/homebrew/bin` não existir ou não for gravável, o script instala em `~/.local/bin/faxina`.

A skill para agentes está em [`skills/faxina/SKILL.md`](skills/faxina/SKILL.md).

## Compilar

Requer macOS 14+ e as Command Line Tools (não precisa do Xcode).

```bash
./scripts/build-app.sh            # gera build/Faxina.app e o binário do CLI
./scripts/build-app.sh --install  # instala o app em /Applications e o CLI no PATH
```

## Créditos

Ideias e abordagens estudadas em [exelban/stats](https://github.com/exelban/stats) (leitura de memória, CPU, bateria e lista de processos) e [PureMac](https://github.com/momenbasel/PureMac) (catálogo de caches e regras de segurança), ambos MIT.
