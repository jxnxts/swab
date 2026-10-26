# Faxina

App de barra de menu para macOS, em Swift/SwiftUI, que mostra memória e disco e faz limpeza rápida de caches e liberação de memória.

## O que faz

- **Memória e disco**: uso de RAM (mesma conta do Monitor de Atividade), pressão de memória, swap e espaço livre. O ícone vira ⚠️ quando a pressão fica crítica ou o disco cai abaixo de 10 GB.
- **Limpeza rápida** das categorias marcadas, com o tamanho de cada uma antes:
  - Caches de apps (`~/Library/Caches`, sem Apple e iCloud)
  - Caches de dev (npm, yarn, bun, uv, pip, Gradle, Cargo, `brew cleanup`)
  - Xcode e simuladores
  - Logs
  - Docker (build cache e imagens sem tag)
  - Modelos e navegadores baixados (Hugging Face, Playwright), desmarcado por padrão
  - Lixeira, desmarcado por padrão
- **Liberar RAM**: roda o `purge` (pede a senha de administrador), que tira o cache de arquivos da RAM.
- **Quem está usando a memória**: processos agrupados por app, com botão para fechar (pede confirmação).
- Opções: mostrar o % da RAM na barra e abrir ao iniciar o Mac.

## Segurança

Só apaga o *conteúdo* das pastas do catálogo, sempre dentro da pasta do usuário. Nunca toca em Documentos, Mesa, Downloads, iCloud, Application Support, Containers, Preferences, `.ssh`, `.aws`, `.claude`, `.config`, e não segue links simbólicos.

## Compilar

Requer macOS 14+ e as Command Line Tools (não precisa do Xcode).

```bash
./scripts/build-app.sh            # gera build/Faxina.app
./scripts/build-app.sh --install  # copia para /Applications e abre
```

## Créditos

Ideias e abordagens estudadas em [exelban/stats](https://github.com/exelban/stats) (leitura de memória) e [PureMac](https://github.com/momenbasel/PureMac) (catálogo de caches e regras de segurança), ambos MIT.
