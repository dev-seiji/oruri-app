<p align="center"><img src="Icon/banner.png" width="100%" alt="Oruri: uma ōruri azul cantando num galho"></p>

<p align="center"><b>Fale. O texto aparece.</b></p>

<p align="center">Ditado para macOS: segure uma tecla, fale, e o texto entra no app em que você está.<br>Também transcreve áudios e vídeos que você arrasta, no próprio Mac ou na nuvem.</p>

<p align="center"><a href="https://oruri-app.vercel.app"><b>oruri-app.vercel.app</b></a> · o site do Oruri</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-1E50A2?style=flat-square&logo=apple&labelColor=0F2350" alt="macOS 14 ou mais novo">
  <img src="https://img.shields.io/badge/Swift-5.9-1E50A2?style=flat-square&logo=swift&logoColor=white&labelColor=0F2350" alt="Swift 5.9">
  <img src="https://img.shields.io/badge/license-GPL--3.0-1E50A2?style=flat-square&labelColor=0F2350" alt="licença GPL-3.0">
  <img src="https://img.shields.io/badge/built%20with-Claude%20Code-C99A1E?style=flat-square&labelColor=0F2350" alt="Feito com o Claude Code">
  <img src="https://img.shields.io/badge/project-portfolio-1E50A2?style=flat-square&labelColor=0F2350" alt="Projeto de portfólio">
</p>

<p align="center"><a href="https://github.com/dev-seiji/oruri-app/actions/workflows/qa.yml"><img src="https://img.shields.io/github/actions/workflow/status/dev-seiji/oruri-app/qa.yml?branch=main&style=flat-square&logo=githubactions&logoColor=white&label=QA&labelColor=0F2350" alt="QA"></a></p>

<p align="center"><a href="README.md">🇺🇸 English</a> · <a href="README.es.md">🇪🇸 Español</a> · 🇧🇷 Português · <a href="README.ja.md">🇯🇵 日本語</a></p>

<p align="center"><b><a href="#funcionalidades">Funcionalidades</a> &nbsp;|&nbsp; <a href="#como-começar">Como começar</a> &nbsp;|&nbsp; <a href="#privacidade">Privacidade</a> &nbsp;|&nbsp; <a href="#como-foi-feito">Como foi feito</a> &nbsp;|&nbsp; <a href="#licença">Licença</a></b></p>

O Oruri é um app de ditado para macOS feito em SwiftUI: segure uma tecla, fale, e o texto aparece no app em que você está digitando.
Ele também transcreve arquivos de áudio e vídeo que você arrasta para ele, um depois do outro.

<p align="center"><a href="video/oruri.mp4"><img src="video/capa.png" width="80%" alt="Assista ao vídeo do Oruri"></a></p>
<p align="center"><sub>O Oruri em 40 segundos (clique para assistir, com som)</sub></p>

<p align="center"><img src="screenshots/home-light.png" width="49%" alt="Home no modo claro"> <img src="screenshots/home-dark.png" width="49%" alt="Home no modo escuro"></p>
<p align="center"><sub>A Home do Oruri no modo claro e no escuro: a linha de canto se mexe com a sua voz.</sub></p>

> [!NOTE]
> Projeto de portfólio, feito com vibe coding junto com o Claude Code: não há app pronto para baixar. Compile a partir do código (veja [Como começar](#como-começar)).

**Versão atual: 0.7.4** — as notas completas ficam no [CHANGELOG.md](CHANGELOG.md) (em inglês) e em Settings › Updates, dentro do app.

O nome vem da ōruri (オオルリ), um passarinho azul e cantor do Japão; o nome quer dizer "grande lápis-lazúli".

## Como foi feito

O Oruri é um projeto pessoal de portfólio, feito com vibe coding junto com o Claude ([Claude Code](https://claude.com/claude-code))
para aprender como as ferramentas de IA se comportam num app de verdade. Eu descrevia o que queria em linguagem simples,
testava cada versão no meu Mac e aprovava cada mudança; o Claude escrevia o código. No caminho:

- um roteiro de 29 itens, feitos um de cada vez, da ideia à versão pronta (da 0.1.0 à 0.7.1, veja o [CHANGELOG.md](CHANGELOG.md));
- toda mudança passa pelo `./qa.sh`: 96 testes automáticos (números por extenso, correções faladas, travas da IA, detecção
  de silêncio…), conferência das traduções nos 4 idiomas da interface, o build e o app abrindo;
- duas varreduras do Claude Security, com todos os achados confirmados corrigidos (na 0.5.7 e na 0.7.1);
- decisões baseadas em medições reais, como os cabeçalhos de limite da Groq e a velocidade do Ollama num Mac de 8 GB.

É código aberto, sob a GPL-3.0, e funciona com motores grátis: transcrição no próprio Mac, Groq com a sua chave de API, e
Groq ou um modelo local do Ollama para a limpeza por IA opcional. Não há download assinado nem versão paga: compile a partir
do código (veja Como começar).

## Funcionalidades

### Ditar

- **Segure uma tecla e fale em qualquer app.** Solte e o texto entra onde o cursor está. A tecla é você quem escolhe (Fn, Command, Option, Control ou Shift, do lado que quiser) ou um atalho composto como ⌃⇧D (qualquer tecla, menos Esc, F1–F12, Backspace e Enter). Dois toques ligam o mãos-livres; Esc cancela.
- **Você pode se corrigir falando.** "pro Pedro, errei, pro Paulo" vira só "pro Paulo" (e também "na quinta, quer dizer, na sexta"). Várias correções seguidas funcionam (vale a última), e os casos simples se resolvem por regras, sem IA.
- **Entrega em qualquer lugar.** Cola com ⌘V ou digita, inclusive em apps Electron e Chromium (Claude, ChatGPT, Chrome, Slack), e mantém ou restaura a área de transferência. Sem onde colar ou sem Acessibilidade, a bolha mostra "Copied · ⌘V"; gravações muito longas só são copiadas, e em apps de IA e terminais o texto vai literal.
- **Ignora áudio sem fala.** Gravações e arquivos em silêncio são descartados pelo volume, em vez de transcritos.

### Transcrever

- **Transcreve no Mac ou na nuvem.** No Mac, com o reconhecimento da Apple (`SpeechAnalyzer` + `SpeechTranscriber` no macOS 26+, `SFSpeechRecognizer` antes): texto pontuado, sem chave e sem o áudio sair do computador. Na nuvem, com a Groq (Whisper large v3 / turbo) e a sua chave guardada no Keychain.
- **Arraste áudios e vídeos para transcrever.** WAV, MP3, M4A, MP4, MOV e outros entram numa fila pela Home, pelo botão de pasta ou por *Abrir com › Oruri*, e são convertidos e transcritos um depois do outro.
- **Entende pontuação falada.** "vírgula", "nova linha", "comma"… viram sinais; palavras de preenchimento saem; números viram dígitos (português e inglês, inclusive versões e decimais como 0.2.1); e um dicionário próprio corrige palavras parecidas.
- **Limpeza por IA, se você quiser.** A Groq (rápida, na nuvem, mesma chave da transcrição) ou um modelo local do Ollama arruma pontuação, maiúsculas e grafia e aplica as correções faladas. Se a IA mudar um número, nome, negação ou palavra, cortar ou reescrever a frase, fica a transcrição original.

### O app

- **Pode ficar só na barra de menus.** Opcional: abre sem a janela e fica no Dock e na barra de menus.
- **Uma interface calma, como um caderno.** Barra lateral (Início, Histórico, Uso, Ajuda) que abre ao passar o mouse, com um botão de menu que deixa ela aberta; no Início, uma linha de canto que se mexe com a sua voz (clique para gravar), seletores de microfone e modelo e os últimos ditados em serifa. Settings numa gaveta com seções que abrem; Dictionary, Pro, aparência (System, Light, Dark) e Settings no topo; Uso com barrinhas de limite e custos; Ajuda com perguntas frequentes, guia de cada tela, busca e contato.
- **Fala quatro idiomas.** Interface em English, Español, Português ou 日本語 (Settings › Advanced › Language), mudando na hora; inglês por padrão. As traduções ficam em `Localization/translations.txt`.
- **Guarda o histórico no seu Mac.** Mostra o que o reconhecedor ouviu ("Heard: …") quando é diferente do texto final, com busca, retentativa das transcrições que falharam, limites de retenção e um comando de shell pós-gravação.

### Motores lado a lado

| | No Mac (Apple) | Groq | Ollama |
|---|---|---|---|
| **O que faz** | Transcreve | Transcreve e limpa o texto | Só limpa o texto |
| **Velocidade** | Rápida | A mais rápida | Depende do seu Mac |
| **Privacidade** | Nada sai do Mac | Áudio e texto vão para a Groq | Nada sai do Mac |
| **Custo** | Grátis | Grátis dentro dos limites diários | Grátis |
| **Precisa de chave** | Não | Sim (grátis) | Não |
| **Precisa de internet** | Não | Sim | Só para baixar o modelo |

**Qual escolher?** Privacidade total: No Mac + Ollama. Velocidade máxima: Groq para as duas coisas. Dá para misturar, por exemplo transcrever no Mac e limpar com a Groq.

## Privacidade

- Com o motor do próprio Mac e o Ollama, nada sai do seu Mac.
- Com a Groq, o áudio gravado (e, na limpeza por IA, o texto) vai para a Groq, usando a sua própria chave de API.
- As chaves de API ficam no Keychain do macOS, nunca em arquivos nem no código. O histórico e as gravações ficam em
  `~/Library/Application Support/Oruri`, com limites de retenção e um botão para apagar tudo.

## Como começar

### Requisitos

- macOS 14 ou mais novo, de preferência com Apple silicon
- Swift 5.9+ (Xcode ou as Command Line Tools)

### Compilar e abrir

1. Clone o repositório e compile o app:

   ```bash
   git clone https://github.com/dev-seiji/oruri-app.git
   cd oruri-app
   ./build-app.sh && open build/Oruri.app
   ```

2. Siga as boas-vindas: libere Microfone, Acessibilidade (para o Oruri colar) e Reconhecimento de Fala, e escolha a tecla de ditado.
3. Opcional: coloque uma [chave grátis da Groq](https://console.groq.com/keys) em Settings › Models para transcrição e limpeza por IA rápidas na nuvem,
   ou instale o [Ollama](https://ollama.com) para uma limpeza por IA que fica no seu Mac.
4. Segure fn e fale.

> [!TIP]
> Quer testar sem configurar nada? O motor do Mac funciona sem chave e sem internet: é só abrir, liberar as permissões e segurar fn.

> [!IMPORTANT]
> Sem a permissão de Acessibilidade o Oruri não consegue colar: o texto fica copiado e a bolha mostra "Copied · ⌘V".

Para conferir tudo depois de uma mudança, rode `./qa.sh`: testes, conferência das traduções, build e o app abrindo.

> [!WARNING]
> O macOS amarra as permissões de Microfone, Reconhecimento de Fala e Acessibilidade à assinatura do app. O `build-app.sh` assina
> com o primeiro certificado local de assinatura de código cujo nome termine em **Local Signing** (por exemplo *Oruri Local Signing*) quando existir um no seu Keychain, então as permissões continuam valendo
> entre um build e outro; sem ele, usa assinatura ad-hoc e o macOS pede as permissões de novo a cada build.

Durante o desenvolvimento, também dá para usar `swift run`.

> Sem o Xcode completo, a macro `@State` do SwiftUI não pode ser expandida, por isso o projeto usa `@LocalState`
> (`Sources/Oruri/LocalState.swift`), um substituto equivalente feito com `StateObject`.

## Estrutura do projeto

| Caminho | O que é |
|---|---|
| `Sources/Oruri/OruriApp.swift` | Início do app, janelas e menu bar |
| `Sources/Oruri/AppState.swift` | Estado observável do app e as `Settings` |
| `Sources/Oruri/Store.swift` | Configurações, histórico e dicionário salvos; chaves de API no Keychain |
| `Sources/Oruri/AudioRecorder.swift` | Gravação do microfone em WAV mono 16 kHz, escolha do microfone |
| `Sources/Oruri/Usage.swift` | Uso da Groq contado no Mac, limites do plano grátis e preços |
| `Sources/Oruri/Transcription.swift` | Transcrição no Mac e na nuvem, conversão de arquivos de áudio e vídeo |
| `Sources/Oruri/TextPipeline.swift` | Pontuação falada, palavras de preenchimento, dicionário, números |
| `Sources/Oruri/LLMCleanup.swift` | Limpeza opcional com Groq ou Ollama, com trava de segurança |
| `Sources/Oruri/Delivery.swift` | Colar/digitar no app em foco, teclas de mídia, abrir ao iniciar sessão, comando pós-gravação |
| `Sources/Oruri/HotkeyMonitor.swift` | Teclas de ditado globais (segurar para falar / dois toques) |
| `Sources/Oruri/DictationController.swift` | Coordena gravar → transcrever → limpar → entregar → histórico |
| `Sources/Oruri/ContentView.swift` | Janela principal, barra lateral, barra do topo, botão de aparência, janela Pro |
| `Sources/Oruri/HomeView.swift` | Home: linha de canto, números, ditados recentes, histórico completo |
| `Sources/Oruri/DictionaryView.swift` | Dicionário próprio |
| `Sources/Oruri/SettingsView.swift` | Gaveta de configurações, suas seções, Usage e a Help |
| `Sources/Oruri/OnboardingView.swift` | Primeiro uso |
| `Sources/Oruri/RecordingIndicator.swift` | Bolha de gravação: ícone do app e linhas da voz, acima do Dock |
| `Sources/Oruri/OllamaService.swift` | Confere se o Ollama está rodando e liga ele sem o Terminal |
| `Sources/Oruri/Theme.swift` | Paleta de cores |
| `Sources/Oruri/Localization.swift` | Idiomas da interface: `T("…")` busca a tradução, o inglês é a chave |
| `Tests/OruriTests/` | Testes automáticos (Swift Testing), rodados pelo `./qa.sh` |
| `qa.sh` | QA depois de toda mudança: testes, traduções, build e abertura |
| `Localization/` | `translations.txt` (todos os textos em es, pt, ja) e `build.py`, que gera e confere os JSON |
| `Icon/` | Fontes do ícone (`oruri.svg` e `oruri-small.svg` para 16–32 px), a silhueta da barra de menus e o `AppIcon.icns` gerado |

## Paleta

Baseada no ruri-iro (瑠璃色), o azul lápis-lazúli tradicional japonês que dá nome à ōruri. Valores do modo claro / escuro.

| Papel | Token | Hex |
|---|---|---|
| Primária (azul ruri) | `brand` | `#1E50A2` / `#6E95E0` |
| Azul-marinho, texto de destaque | `brandDeep` | `#0F2350` / `#BCD0F5` |
| Azul suave, item selecionado | `brandSoft` | `#E6EDF8` / `#17233D` |
| Dourado, Pro e detalhes | `highlight` | `#C99A1E` / `#E3B94A` |
| Fundo | `contentBackground` | `#FFFFFF` / `#0D1220` |
| Superfície | `statsBackground` | `#F4F6FA` / `#161D2E` |
| Texto principal | `primaryText` | `#1A1F2B` / `#E8ECF4` |
| Texto secundário | `secondaryText` | `#5D6573` / `#A2ABBC` |
| Gravando | `recording` | `#D94A3D` / `#E5675B` |

## Agradecimentos

- O framework Speech da Apple (`SpeechAnalyzer` e `SFSpeechRecognizer`), para a transcrição no próprio Mac
- A [Groq](https://groq.com), pela transcrição rápida com Whisper e pelos modelos de texto
- O [Ollama](https://ollama.com), para rodar a limpeza por IA localmente
- O [Claude Code](https://claude.com/claude-code), o par de programação com IA com quem este app foi feito com vibe coding

## Como contribuir

Relatos de bug e sugestões são bem-vindos como issues; pull requests de código não são aceitos por enquanto. Veja o [CONTRIBUTING.md](CONTRIBUTING.md).
Falhas de segurança: veja o [SECURITY.md](SECURITY.md).

## Licença

[GPL-3.0](LICENSE).

---

<p align="center"><img src="Icon/banner.png" width="420" alt="Oruri"></p>

<p align="center"><b><a href="#funcionalidades">Funcionalidades</a> · <a href="#como-começar">Como começar</a> · <a href="CHANGELOG.md">CHANGELOG</a> · <a href="LICENSE">Licença GPL-3.0</a></b></p>

<p align="center"><sub>Feito com ♥ e o Claude Code · <a href="#readme">↑ voltar ao topo</a></sub></p>
