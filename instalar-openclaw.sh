#!/usr/bin/env bash
# OpenClaw - instalador assistido para Linux Mint/Ubuntu
# Instala no usuário atual, configura autenticação OpenAI/Anthropic e Gateway.
set -Eeuo pipefail

VERSION="1.1"
LOG="$HOME/openclaw-install-$(date +%Y%m%d-%H%M%S).log"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
info(){ echo -e "${BLUE}[INFO]${NC} $*"; }
ok(){ echo -e "${GREEN}[OK]${NC} $*"; }
warn(){ echo -e "${YELLOW}[ATENÇÃO]${NC} $*"; }
fail(){ echo -e "${RED}[ERRO]${NC} $*" >&2; exit 1; }
ask_yes_no(){
  local prompt="$1" answer
  read -r -p "$prompt [s/N]: " answer
  [[ "$answer" =~ ^([sS]|[sS][iI][mM])$ ]]
}
pause(){ read -r -p "Pressione ENTER para continuar..."; }

# Salva a saída de todo o processo em um log local.
exec > >(tee -a "$LOG") 2>&1

clear 2>/dev/null || true
echo "=============================================================="
echo "             OPENCLAW - INSTALADOR ASSISTIDO"
echo "=============================================================="
echo "Versão do script: $VERSION"
echo "Usuário: ${USER:-$(id -un)}"
echo "Log: $LOG"
echo

if [[ "${EUID}" -eq 0 ]]; then
  fail "Não execute como root nem com sudo. Entre no Linux Mint com seu usuário normal e execute ./instalar-openclaw.sh"
fi

if ! grep -qiE 'Linux Mint|Ubuntu|Debian' /etc/os-release; then
  warn "Este script foi preparado para Linux Mint/Ubuntu/Debian. Pode funcionar em outras distribuições, mas não foi validado nelas."
fi

if ! command -v sudo >/dev/null 2>&1; then
  fail "O comando sudo não foi encontrado. Instale/configure sudo e tente novamente."
fi

echo "Este instalador vai:"
echo "  1. Verificar pré-requisitos (sem atualizar apt nem instalar pacotes)."
echo "  2. Instalar/atualizar OpenClaw no usuário atual (sem sudo npm)."
echo "  3. Configurar login ChatGPT/Codex, Claude Code, ou ambos."
echo "  4. Opcionalmente definir modelo principal e fallback."
echo "  5. Configurar o serviço Gateway e verificar a instalação."
echo
warn "Não apaga configurações antigas, credenciais ou serviços de outra instalação automaticamente."
if ! ask_yes_no "Deseja continuar?"; then exit 0; fi

# Pré-verificação: não atualiza apt nem instala pacotes do sistema.
# O usuário prepara o sistema previamente; aqui apenas verificamos ferramentas básicas.
info "Verificando pré-requisitos (sem executar apt update ou instalar pacotes)..."
for cmd in curl git; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    fail "O comando '$cmd' não foi encontrado. Instale-o antes de continuar (por exemplo: sudo apt install $cmd) e execute o script novamente."
  fi
done

if ! command -v node >/dev/null 2>&1 || ! command -v npm >/dev/null 2>&1; then
  warn "Node.js ou npm não encontrado. O instalador oficial tentará preparar o ambiente; se não conseguir, instale a versão exigida pelo OpenClaw e execute novamente."
else
  info "Node.js: $(node --version) | npm: $(npm --version)"
fi
ok "Pré-requisitos básicos verificados. Nenhum pacote do sistema foi instalado."

# Instalação oficial do OpenClaw. O instalador configura prefixo npm local se necessário.
info "Executando instalador oficial do OpenClaw..."
curl -fsSL https://openclaw.ai/install.sh | bash

# Atualiza PATH desta sessão e configura para próximos terminais.
if [[ -d "$HOME/.npm-global/bin" ]]; then
  export PATH="$HOME/.npm-global/bin:$PATH"
  if ! grep -Fq '$HOME/.npm-global/bin' "$HOME/.bashrc" 2>/dev/null; then
    printf '\n# OpenClaw - npm global do usuário\nexport PATH="$HOME/.npm-global/bin:$PATH"\n' >> "$HOME/.bashrc"
  fi
fi
if [[ -d "$HOME/.local/bin" ]]; then
  export PATH="$HOME/.local/bin:$PATH"
fi
hash -r

command -v openclaw >/dev/null 2>&1 || fail "OpenClaw foi instalado, mas o executável não está no PATH. Feche e abra o terminal ou confira $HOME/.bashrc."
ok "OpenClaw instalado: $(command -v openclaw)"
openclaw --version || true

# Diagnóstico inicial, sem apagar dados.
info "Executando diagnóstico/migração segura de configuração..."
if openclaw doctor --fix; then
  ok "Diagnóstico concluído."
else
  warn "O doctor encontrou algo que não conseguiu corrigir. O log contém a mensagem; continuaremos sem apagar o serviço antigo."
fi

echo
echo "================ AUTENTICAÇÃO DE IA ================"
echo "Escolha quais provedores deseja conectar:"
echo "  1) ChatGPT / OpenAI Codex (login pela conta ChatGPT)"
echo "  2) Claude (reutilizar login do Claude Code)"
echo "  3) Ambos (ChatGPT e Claude)"
echo "  4) Pular autenticação por enquanto"
read -r -p "Opção [1-4]: " PROVIDER_CHOICE

DO_OPENAI=0; DO_CLAUDE=0
case "$PROVIDER_CHOICE" in
  1) DO_OPENAI=1 ;;
  2) DO_CLAUDE=1 ;;
  3) DO_OPENAI=1; DO_CLAUDE=1 ;;
  4) ;;
  *) warn "Opção inválida. Pulando autenticação." ;;
esac

if [[ "$DO_OPENAI" -eq 1 ]]; then
  echo
  info "Iniciando login OpenAI/Codex. Um código ou janela de autorização poderá aparecer."
  echo "Entre com a conta ChatGPT que deseja usar e autorize o acesso."
  if openclaw models auth login --provider openai --device-code --set-default; then
    ok "Autenticação OpenAI concluída."
  else
    warn "Login OpenAI não foi concluído. Você pode tentar depois com: openclaw models auth login --provider openai"
  fi
fi

if [[ "$DO_CLAUDE" -eq 1 ]]; then
  echo
  if ! command -v claude >/dev/null 2>&1; then
    info "Claude Code não encontrado. Instalando no usuário atual (sem sudo)..."
    if curl -fsSL https://claude.ai/install.sh | bash; then
      [[ -d "$HOME/.local/bin" ]] && export PATH="$HOME/.local/bin:$PATH"
      [[ -d "$HOME/.claude/bin" ]] && export PATH="$HOME/.claude/bin:$PATH"
      hash -r
    else
      warn "Instalação do Claude Code falhou."
    fi
  fi

  if command -v claude >/dev/null 2>&1; then
    ok "Claude Code encontrado: $(command -v claude)"
    echo "Será aberto o login da Anthropic. Conclua no navegador."
    if claude auth login && claude auth status --text; then
      info "Vinculando a autenticação do Claude Code ao OpenClaw..."
      if openclaw models auth login --provider anthropic --method cli --set-default; then
        ok "Autenticação Claude concluída."
      else
        warn "O OpenClaw não conseguiu reutilizar a sessão Claude. Confira se Claude Code está autenticado e tente novamente."
      fi
    else
      warn "Login do Claude Code não foi concluído."
    fi
  else
    warn "O comando 'claude' não ficou disponível. Pulei a integração Claude."
  fi
fi

echo
echo "================ MODELO PRINCIPAL / FALLBACK ================"
if openclaw models status; then
  echo
  if [[ "$DO_OPENAI" -eq 1 && "$DO_CLAUDE" -eq 1 ]]; then
    echo "Os dois provedores foram selecionados. Você pode configurar um como principal e o outro como fallback."
    echo "Modelos disponíveis OpenAI:"
    openclaw models list --provider openai || true
    echo
    echo "Modelos disponíveis Anthropic:"
    openclaw models list --provider anthropic || true
    echo
    if ask_yes_no "Deseja informar manualmente os IDs exatos para principal e fallback agora?"; then
      read -r -p "ID completo do modelo PRINCIPAL (ex.: openai/gpt-6-astra): " PRIMARY_MODEL
      read -r -p "ID completo do modelo FALLBACK (ex.: anthropic/ID-que-apareceu-na-lista): " FALLBACK_MODEL
      if [[ -n "$PRIMARY_MODEL" && -n "$FALLBACK_MODEL" ]]; then
        openclaw models set "$PRIMARY_MODEL"
        openclaw models fallbacks add "$FALLBACK_MODEL"
        ok "Modelo principal e fallback configurados."
      else
        warn "IDs vazios; não alterei a seleção de modelos."
      fi
    fi
  elif [[ "$DO_OPENAI" -eq 1 || "$DO_CLAUDE" -eq 1 ]]; then
    echo "O login pode já ter selecionado um modelo padrão."
    if ask_yes_no "Deseja visualizar o catálogo de modelos deste provedor?"; then
      [[ "$DO_OPENAI" -eq 1 ]] && openclaw models list --provider openai || true
      [[ "$DO_CLAUDE" -eq 1 ]] && openclaw models list --provider anthropic || true
    fi
  fi
else
  warn "Ainda não há modelo autenticado/configurado."
fi

echo
echo "================ GATEWAY ================"
info "Verificando se existe Gateway antigo ou serviço de outra instalação..."
openclaw gateway status --deep || true

echo
warn "Se aparecer aviso de que o serviço pertence a outra instalação, este script NÃO vai removê-lo automaticamente."
echo "Isso evita apagar um serviço ou configuração sem confirmar sua origem."
if ask_yes_no "Deseja executar o assistente clássico para configurar Gateway e serviço em segundo plano?"; then
  echo "No assistente, escolha Gateway local e mantenha as opções desejadas."
  openclaw onboard --classic --install-daemon || warn "O assistente não terminou. Veja o log e a seção de solução de problemas abaixo."
fi

echo
echo "================ VERIFICAÇÃO FINAL ================"
openclaw models status || true
openclaw gateway status --deep || true

echo
echo "=============================================================="
ok "Processo finalizado."
echo "Log completo: $LOG"
echo
echo "Comandos úteis:"
echo "  openclaw models status"
echo "  openclaw models list"
echo "  openclaw gateway status --deep"
echo "  openclaw gateway start"
echo "  openclaw dashboard"
echo
echo "Se o Desktop Companion não encontrar o Gateway, confirme que o Gateway está ativo."
echo "Endereço local padrão do Control UI: http://127.0.0.1:18789/"
echo
echo "Para suporte, envie o arquivo de log (remova tokens/chaves antes de compartilhar)."
