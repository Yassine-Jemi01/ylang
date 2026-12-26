import { useEffect, useRef, useState } from 'react';
import { DropdownMenu, Tabs } from 'radix-ui';
import {
  FiArrowRight,
  FiArrowUpRight,
  FiBookOpen,
  FiCheck,
  FiChevronDown,
  FiCode,
  FiCpu,
  FiCopy,
  FiGithub,
  FiLayers,
  FiMonitor,
  FiMenu,
  FiTerminal,
  FiX
} from 'react-icons/fi';
import { SiApple, SiC, SiLinux } from 'react-icons/si';
import LogoLoop from './components/LogoLoop.jsx';
import TextLoop from './components/TextLoop.jsx';

const REPO = 'https://github.com/Yassine-Jemi01/ylang';
const SITE = 'https://yassine-jemi01.github.io/ylang/';
const BOOK = `${SITE}learn/index.html`;
const DOCS = `${SITE}docs.html`;

function ScrollReveal({ children, className = '' }) {
  const revealRef = useRef(null);

  useEffect(() => {
    const element = revealRef.current;
    if (!element) return;

    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
      element.classList.add('is-visible');
      return;
    }

    if (!('IntersectionObserver' in window)) {
      element.classList.add('is-visible');
      return;
    }

    const observer = new IntersectionObserver(([entry]) => {
      if (entry.isIntersecting) {
        element.classList.add('is-visible');
        observer.unobserve(element);
      }
    }, {
      threshold: 0.12,
      rootMargin: '0px 0px -48px 0px'
    });

    observer.observe(element);
    return () => observer.disconnect();
  }, []);

  return <div ref={revealRef} className={`scroll-reveal ${className}`.trim()}>{children}</div>;
}

const installCommands = {
  fedora: 'sudo dnf install gcc make clang',
  ubuntu: 'sudo apt install build-essential clang make',
  macos: 'xcode-select --install\nbrew install make llvm'
};

const ecosystem = [
  { node: <SiC />, title: 'C17 compiler', hoverColor: '#80c8f0' },
  { node: <SiLinux />, title: 'Linux', hoverColor: '#ffb27a' },
  { node: <SiApple />, title: 'macOS', hoverColor: '#dce9f5' },
  { node: <FiMonitor />, title: 'Windows · UCRT64', hoverColor: '#80c8f0' },
  { node: <FiCpu />, title: 'GCC / Clang', hoverColor: '#a9c7e4' },
  { node: <FiTerminal />, title: 'Terminal UI', hoverColor: '#ffb27a' },
  { node: <FiGithub />, title: 'Open source', href: REPO, hoverColor: '#dce9f5' }
];

function Mark() {
  return <img className="brand-mark" src="./ylang-mark.svg" alt="" width="32" height="32" />;
}

function CopyButton({ value, label = 'Copy', className = '' }) {
  const [copied, setCopied] = useState(false);
  async function copy() {
    try {
      await navigator.clipboard.writeText(value);
      setCopied(true);
      window.setTimeout(() => setCopied(false), 1600);
    } catch {
      const field = document.createElement('textarea');
      field.value = value;
      field.setAttribute('readonly', '');
      field.style.position = 'fixed';
      field.style.opacity = '0';
      document.body.appendChild(field);
      field.select();
      const ok = document.execCommand('copy');
      field.remove();
      if (ok) {
        setCopied(true);
        window.setTimeout(() => setCopied(false), 1600);
      }
    }
  }
  return (
    <button className={`copy-button ${className}`.trim()} type="button" onClick={copy} aria-label={copied ? 'Copied' : label}>
      {copied ? <FiCheck aria-hidden="true" /> : <FiCopy aria-hidden="true" />}
      <span>{copied ? 'Copied' : label}</span>
    </button>
  );
}

function Header() {
  const [menuOpen, setMenuOpen] = useState(false);
  return (
    <header className="site-header">
      <div className="container nav-wrap">
        <a className="brand" href="#top" aria-label="YLang home">
          <img className="brand-wordmark" src="./ylang-logo-dark.svg" alt="YLang" width="112" height="37" />
          <span className="brand-version">2.4.0.1</span>
        </a>
        <button className="mobile-menu" type="button" aria-label={menuOpen ? 'Close navigation' : 'Open navigation'} aria-expanded={menuOpen} onClick={() => setMenuOpen(v => !v)}>
          {menuOpen ? <FiX /> : <FiMenu />}
        </button>
        <nav className={`site-nav ${menuOpen ? 'site-nav--open' : ''}`} aria-label="Main navigation">
          <a href="#language" onClick={() => setMenuOpen(false)}>Language</a>
          <a href="#preview" onClick={() => setMenuOpen(false)}>2.4.0.1 release</a>
          <a href="#install" onClick={() => setMenuOpen(false)}>Get started</a>
          <a href={`${SITE}blog/`} onClick={() => setMenuOpen(false)}>Blog</a>
          <DropdownMenu.Root>
            <DropdownMenu.Trigger asChild>
              <button className="nav-dropdown-trigger" type="button">
                Resources <FiChevronDown aria-hidden="true" />
              </button>
            </DropdownMenu.Trigger>
            <DropdownMenu.Portal>
              <DropdownMenu.Content className="resource-menu" align="end" sideOffset={10}>
                <DropdownMenu.Item className="resource-menu-item" asChild>
                  <a href={BOOK}><FiBookOpen /> The YLang Book <FiArrowUpRight className="menu-external" /></a>
                </DropdownMenu.Item>
                <DropdownMenu.Item className="resource-menu-item" asChild>
                  <a href={DOCS}><FiLayers /> Reference & docs <FiArrowUpRight className="menu-external" /></a>
                </DropdownMenu.Item>
                <DropdownMenu.Item className="resource-menu-item" asChild>
                  <a href={`${SITE}learn/reference/HTTP.html`}><FiCode /> HTTP & API requests <FiArrowUpRight className="menu-external" /></a>
                </DropdownMenu.Item>
                <DropdownMenu.Item className="resource-menu-item" asChild>
                  <a href={`${SITE}learn/reference/DEBUGGER.html`}><FiTerminal /> Debugger CLI subset <FiArrowUpRight className="menu-external" /></a>
                </DropdownMenu.Item>
                <DropdownMenu.Item className="resource-menu-item" asChild>
                  <a href={`${SITE}learn/reference/CLI.html`}><FiTerminal /> CLI reference <FiArrowUpRight className="menu-external" /></a>
                </DropdownMenu.Item>
                <DropdownMenu.Item className="resource-menu-item" asChild>
                  <a href={`${SITE}learn/ylanglings.html`}><FiCode /> YLanglings exercises <FiArrowUpRight className="menu-external" /></a>
                </DropdownMenu.Item>
                <DropdownMenu.Item className="resource-menu-item" asChild>
                  <a href={`${SITE}learn/reference/JSON.html`}><FiCode /> JSON support <FiArrowUpRight className="menu-external" /></a>
                </DropdownMenu.Item>
                <DropdownMenu.Item className="resource-menu-item" asChild>
                  <a href={`${SITE}learn/reference/CHANGELOG-2.3.0.html`}><FiLayers /> 2.3.0 release archive <FiArrowUpRight className="menu-external" /></a>
                </DropdownMenu.Item>
                <DropdownMenu.Item className="resource-menu-item" asChild>
                  <a href={`https://github.com/Yassine-Jemi01/ylang/releases/tag/v2.4.0.1`}><FiLayers /> 2.4.0.1 maintenance release notes <FiArrowUpRight className="menu-external" /></a>
                </DropdownMenu.Item>
                <DropdownMenu.Item className="resource-menu-item" asChild>
                  <a href={`${SITE}learn/reference/ROADMAP-2.4.0.html`}><FiLayers /> 2.4.0 release scope <FiArrowUpRight className="menu-external" /></a>
                </DropdownMenu.Item>
              </DropdownMenu.Content>
            </DropdownMenu.Portal>
          </DropdownMenu.Root>
        </nav>
        <details className="language-switcher">
          <summary aria-label="Select site language">EN <FiChevronDown aria-hidden="true" /></summary>
          <div className="language-menu">
            <a href={SITE} lang="en" hreflang="en" aria-current="page">English (EN)</a>
            <a href={`${SITE}ar/`} lang="ar" hreflang="ar">العربية (AR)</a>
          </div>
        </details>
        <a className="nav-github" href={REPO} target="_blank" rel="noreferrer">
          <FiGithub aria-hidden="true" /> <span>GitHub</span><FiArrowUpRight className="nav-external" aria-hidden="true" />
        </a>
      </div>
    </header>
  );
}

function HeroPreview() {
  return (
    <div className="hero-preview-wrap" aria-label="YLang code and compiler output">
      <div className="hero-preview-glow" aria-hidden="true" />
      <section className="hero-preview">
        <div className="preview-window-bar">
          <div className="preview-window-title">
            <span className="preview-window-dots" aria-hidden="true"><i /><i /><i /></span>
            <span>hello.yl</span>
          </div>
          <span className="preview-window-tag">YLANG SOURCE</span>
        </div>
        <pre className="preview-code"><code><span className="preview-line"><span className="preview-ln">1</span><span><b>fn</b> <i>int</i> <em>main</em>() {'{'}</span></span>
<span className="preview-line"><span className="preview-ln">2</span><span>    <b>let</b> start: <i>int</i> = <strong>40</strong>;</span></span>
<span className="preview-line"><span className="preview-ln">3</span><span>    <b>mut</b> answer: <i>int</i> = start + <strong>2</strong>;</span></span>
<span className="preview-line"><span className="preview-ln">4</span><span>    <em>print</em>(<q>Hello from YLang:</q>, answer);</span></span>
<span className="preview-line"><span className="preview-ln">5</span><span>    <b>return</b> 0;</span></span>
<span className="preview-line"><span className="preview-ln">6</span><span>{'}'}</span></span></code></pre>
        <div className="preview-terminal">
          <div className="preview-terminal-heading"><span><i /> TERMINAL</span><span>EXAMPLE OUTPUT</span></div>
          <pre><code><span className="preview-prompt">$</span> ylang build hello.yl -o hello
<span className="preview-success">✓</span> Compiled to native executable
<span className="preview-prompt">$</span> ./hello
Hello from YLang: 42</code></pre>
        </div>
        <div className="preview-window-foot"><span><i /> C17 BACKEND</span><span>GCC / CLANG</span><span>NATIVE OUTPUT</span></div>
      </section>
    </div>
  );
}

function Hero() {
  return (
    <section className="hero" id="top">
      <div className="container hero-grid">
        <div className="hero-copy">
          <p className="eyebrow"><span className="eyebrow-mark" /> OPEN SOURCE · BUILT IN THE OPEN</p>
          <div className="release-pill"><span className="release-dot" /> Maintenance release <span className="pill-divider" /> v2.4.0.1</div>
          <h1>Readable code.<br /><span>Native programs.</span></h1>
          <p className="hero-lede">A compiled programming language with explicit types, helpful diagnostics, and a compiler you can explore. Clear syntax in your editor; a native executable at the end.</p>
          <div className="hero-actions">
            <a className="button button-primary" href="#install">Get started <FiArrowRight aria-hidden="true" /></a>
            <a className="button button-secondary" href="https://github.com/Yassine-Jemi01/ylang/tree/main/editors/vscode">Install the editor extension <FiArrowUpRight aria-hidden="true" /></a>
            <a className="button button-secondary" href={BOOK}>Read the book <FiBookOpen aria-hidden="true" /></a>
          </div>
          <p className="hero-footnote"><FiCode aria-hidden="true" /> Small language. Real compiler. Open source.</p>
          <a className="hero-dev-link" href={`https://github.com/Yassine-Jemi01/ylang/releases/tag/v2.4.0.1`}>
            <span className="hero-dev-dot" aria-hidden="true" />
            Read the YLang 2.4.0.1 maintenance release notes
            <FiArrowUpRight aria-hidden="true" />
          </a>
        </div>
        <HeroPreview />
      </div>
      <div className="hero-bottom-line" aria-hidden="true" />
    </section>
  );
}

function Ecosystem() {
  return (
    <section className="ecosystem" aria-label="Platforms and toolchain">
      <div className="container ecosystem-inner">
        <p className="ecosystem-label">A compiler-focused toolchain</p>
        <div className="ecosystem-loop">
          <LogoLoop
            logos={ecosystem}
            speed={42}
            direction="left"
            logoHeight={27}
            gap={44}
            hoverSpeed={0}
            scaleOnHover
            fadeOut
            fadeOutWidth={0.09}
            labels="inline"
            muted={0.12}
            ariaLabel="YLang toolchain and platform ecosystem"
          />
        </div>
      </div>
    </section>
  );
}

function FeatureCard({ number, icon, title, description, meta }) {
  return (
    <article className="feature-card">
      <div className="feature-card-top"><span className="feature-number">{number}</span><span className="feature-icon">{icon}</span></div>
      <h3>{title}</h3>
      <p>{description}</p>
      <span className="feature-meta">{meta}</span>
    </article>
  );
}

function LanguageSection() {
  return (
    <section className="section language-section" id="language">
      <div className="container">
        <div className="section-heading">
          <p className="eyebrow"><span className="eyebrow-mark" /> THE LANGUAGE</p>
          <h2>Made to be understood.</h2>
          <p>YLang keeps the core small and explicit, so the code is easy to read and errors are easier to trace.</p>
        </div>
        <div className="feature-grid">
          <FeatureCard number="01" icon={<FiCode />} title="Explicit types" description="Declare what a value is. The compiler checks types and initialization before it builds a program." meta="READABLE BY DEFAULT" />
          <FeatureCard number="02" icon={<FiCheck />} title="Useful diagnostics" description="Catch common mistakes early with messages that point you toward the source of a problem." meta="FEEDBACK BEFORE BUILD" />
          <FeatureCard number="03" icon={<FiTerminal />} title="Compiled output" description="The default backend generates C and invokes GCC or Clang to build a native executable." meta="NO INTERPRETER LOOP" />
        </div>
        <div className="text-loop-band" aria-label="YLang principles">
          <TextLoop
            text="OPEN SOURCE · EXPLICIT TYPES · NATIVE BUILDS"
            shape="wave"
            speed={24}
            separator="—"
            curviness={25}
            fontSize={25}
            fontWeight={750}
            letterSpacing={1.8}
            ribbon={false}
            color="#80c8f0"
            edgeFade={0.65}
            pauseOnHover
            draggable={false}
            scrollBoost={0}
          />
        </div>
      </div>
    </section>
  );
}


function DevelopmentSection() {
  return (
    <section className="section preview-section" id="preview">
      <div className="container">
        <div className="section-heading">
          <p className="eyebrow"><span className="eyebrow-mark" /> 2.4.0.1 / MAINTENANCE RELEASE</p>
          <h2>More control. Clear boundaries.</h2>
          <p>YLang 2.4.0.1 is the latest maintenance release in the 2.4 Mango line. It adds the filesystem and process APIs, typed input helpers, clearer compiler diagnostics, debugger preflight checks, and YLanglings improvements while preserving the 2.4 language model.</p>
        </div>
        <div className="feature-grid preview-grid">
          <FeatureCard
            number="01"
            icon={<FiCheck />}
            title="Explicit mutability"
            description="Bindings declared with let are immutable by default. Use mut or let mut when reassignment is intended; immutable reassignment is rejected."
            meta="LET · MUT · COMPILE-TIME CHECKS"
          />
          <FeatureCard
            number="02"
            icon={<FiCode />}
            title="Integer bitwise operators"
            description="The C backend supports AND, OR, XOR, complement, and shifts with integer type checks, defined precedence, and checked shift counts."
            meta="C BACKEND · INTEGER ONLY"
          />
          <FeatureCard
            number="03"
            icon={<FiLayers />}
            title="Structs and enums"
            description="The documented subset includes typed structs, unit enums, and exhaustive matching. Payload variants, methods, and recursive by-value layouts are excluded."
            meta="BOUNDED LANGUAGE SUBSET"
          />
          <FeatureCard
            number="04"
            icon={<FiCpu />}
            title="Ownership and binary I/O"
            description="The C backend includes move-and-cleanup owned strings, conservative local lexical `&T` / `&mut T` references, and synchronous byte-oriented file and buffer APIs. Returned references and non-lexical lifetime analysis are not supported."
            meta="C BACKEND · OWNERSHIP · LEXICAL REFERENCES"
          />
          <FeatureCard
            number="05"
            icon={<FiCode />}
            title="HTTP and JSON"
            description="Use bounded libcurl HTTP tasks and pull streams alongside native JSON parsing and immutable raw-text builders. This is not general-purpose async/await."
            meta="LIBCURL · JSON · BOUNDED TASKS"
          />
          <FeatureCard
            number="06"
            icon={<FiMonitor />}
            title="GUI, Voice and editors"
            description="The 2.4 test scope covers Linux SDL2 dummy-video GUI/Game2D and mock/headless Voice lifecycle paths. VS Code, Neovim and Tree-sitter integrations have defined tested surfaces; full Zed runtime packaging is deferred."
            meta="HEADLESS TEST SCOPE · EDITOR TOOLING"
          />
          <FeatureCard
            number="07"
            icon={<FiTerminal />}
            title="Native debugging"
            description="Build with source-line directives, -O0, debug symbols and frame pointers, then launch GDB on Linux or LLDB on macOS. VS Code can start the same workflow in its integrated terminal."
            meta="CLI WRAPPER · GDB / LLDB · NO DAP"
          />
        </div>
        <div className="preview-links">
          <a className="text-link" href={SITE + 'learn/reference/ROADMAP-2.4.0.html'}>2.4.0 release scope <FiArrowUpRight aria-hidden="true" /></a>
          <a className="text-link" href={SITE + 'learn/reference/CHANGELOG-2.4.0.1.html'}>2.4.0.1 maintenance release notes <FiArrowUpRight aria-hidden="true" /></a>
          <a className="text-link" href={SITE + 'learn/reference/HTTP.html'}>HTTP and streaming guide <FiArrowUpRight aria-hidden="true" /></a>
          <a className="text-link" href={SITE + 'learn/reference/JSON.html'}>JSON standard-library guide <FiArrowUpRight aria-hidden="true" /></a>
          <a className="text-link" href={SITE + 'learn/reference/DEBUGGER.html'}>Debugger CLI guide <FiArrowUpRight aria-hidden="true" /></a>
          <a className="text-link" href={SITE + 'learn/reference/CHANGELOG-2.3.0.html'}>YLang 2.3.0 release archive <FiArrowUpRight aria-hidden="true" /></a>
          <a className="text-link" href={SITE + 'learn/reference/SECURITY.html'}>Security model and HTTP defaults <FiArrowUpRight aria-hidden="true" /></a>
          <a className="text-link" href={SITE + 'learn/reference/PERFORMANCE.html'}>Performance benchmarks <FiArrowUpRight aria-hidden="true" /></a>
        </div>
      </div>
    </section>
  );
}
function InstallSection() {
  return (
    <section className="section install-section" id="install">
      <div className="container install-grid">
        <div className="install-copy">
          <p className="eyebrow"><span className="eyebrow-mark" /> START HERE</p>
          <h2>From source to<br /><span>your first build.</span></h2>
          <p>Build the compiler, check a program, then produce a native executable. The repository includes the compiler, tests, and language documentation.</p>
          <a className="text-link" href={BOOK}>Follow the getting-started guide <FiArrowUpRight aria-hidden="true" /></a>
          <div className="install-note"><span className="note-mark">i</span><p>The C17 backend is the only supported code-generation workflow. The native debugger CLI wrapper is supported on Linux (GDB) and macOS (LLDB); Windows interactive debugging remains unsupported, and VS Code launches the terminal workflow rather than a Debug Adapter Protocol session. GUI/Game2D and Voice checks cover Linux headless/mock lifecycles only. FFI remains partial and import-only. Non-lexical lifetime analysis and escaping references, full Windows parity, NixOS runtime validation, full YSPM security, FFI exports/aggregates/callbacks/variadics, generalized pointers, generics/traits/impl, general dynamic collections, and general async/concurrency remain incomplete or deferred as recorded in the 2.4 roadmap.</p></div>
        </div>
        <div className="install-panel">
          <div className="install-panel-heading">
            <span className="panel-step">01</span>
            <div><h3>Install the build tools</h3><p>Choose your development environment.</p></div>
          </div>
          <Tabs.Root className="install-tabs" defaultValue="fedora">
            <Tabs.List className="install-tab-list" aria-label="Operating system">
              <Tabs.Trigger className="install-tab" value="fedora"><SiLinux aria-hidden="true" /> Fedora</Tabs.Trigger>
              <Tabs.Trigger className="install-tab" value="ubuntu">Ubuntu</Tabs.Trigger>
              <Tabs.Trigger className="install-tab" value="macos"><SiApple aria-hidden="true" /> macOS</Tabs.Trigger>
            </Tabs.List>
            {Object.entries(installCommands).map(([os, command]) => (
              <Tabs.Content className="install-tab-content" value={os} key={os}>
                <pre><code>{command}</code></pre>
                <CopyButton value={command} label="Copy command" />
              </Tabs.Content>
            ))}
          </Tabs.Root>
          <div className="install-divider" />
          <div className="install-panel-heading">
            <span className="panel-step">02</span>
            <div><h3>Set up your editor</h3><p>Install YLang support and the Run Code button.</p></div>
          </div>
          <div className="editor-install">
            <p>Already have VS Code or VSCodium? Run this one command in a terminal:</p>
            <div className="shell-block">
              <CopyButton value="curl -fsSL https://raw.githubusercontent.com/Yassine-Jemi01/ylang/main/editors/vscode/install.sh | bash" label="Copy install command" />
              <pre><code>curl -fsSL https://raw.githubusercontent.com/Yassine-Jemi01/ylang/main/editors/vscode/install.sh | bash</code></pre>
            </div>
            <p className="install-result"><FiCheck aria-hidden="true" /> Installs the compiler, YLang language support, Code Runner, and Error Lens.</p>
            <a className="text-link" href="https://github.com/Yassine-Jemi01/ylang/tree/main/editors/vscode">Manual installation guide <FiArrowUpRight aria-hidden="true" /></a>
          </div>
          <div className="install-divider" />
          <div className="install-panel-heading">
            <span className="panel-step">03</span>
            <div><h3>Or build from source</h3><p>For compiler development and testing.</p></div>
          </div>
          <div className="shell-block">
            <CopyButton value={'git clone https://github.com/Yassine-Jemi01/ylang.git\ncd ylang\nmake\nmake test'} label="Copy steps" />
            <pre><code><span>git clone https://github.com/Yassine-Jemi01/ylang.git</span><span>cd ylang</span><span>make</span><span>make test</span></code></pre>
          </div>
          <p className="install-result"><FiCheck aria-hidden="true" /> Compiler output: <code>build/ylang</code></p>
        </div>
      </div>
    </section>
  );
}

function NextSteps() {
  const items = [
    { icon: <FiBookOpen />, title: 'The YLang Book', text: 'A guided path through the language, with deeper explanations and examples.', href: BOOK, label: 'Start learning' },
    { icon: <FiCode />, title: 'YLanglings', text: 'Practice YLang through focused programming exercises.', href: `${SITE}learn/ylanglings.html`, label: 'Solve exercises' },
    { icon: <FiLayers />, title: 'Documentation', text: 'Compiler, platform, library, and backend notes.', href: DOCS, label: 'Explore docs' },
    { icon: <FiGithub />, title: 'Source code', text: 'Read the compiler, tests, and active development.', href: REPO, label: 'View repository' }
  ];
  return (
    <section className="section next-section" id="community">
      <div className="container">
        <div className="next-intro">
          <div><p className="eyebrow"><span className="eyebrow-mark" /> KEEP GOING</p><h2>Pick up where you are.</h2></div>
          <p>Whether you're learning the syntax or looking through the compiler, the next step is open to you.</p>
        </div>
        <div className="next-grid">
          {items.map(item => <a className="next-card" key={item.title} href={item.href} target={item.href.startsWith('http') ? '_blank' : undefined} rel={item.href.startsWith('http') ? 'noreferrer' : undefined}>
            <span className="next-icon">{item.icon}</span><h3>{item.title}</h3><p>{item.text}</p><span className="next-link">{item.label} <FiArrowUpRight aria-hidden="true" /></span>
          </a>)}
        </div>
      </div>
    </section>
  );
}

function Footer() {
  return (
    <footer className="site-footer">
      <div className="container footer-main">
        <a className="brand footer-brand" href="#top"><Mark /><span>YLang</span></a>
        <p>Readable code. Native programs.</p>
        <div className="footer-links">
          <a href={BOOK}>Book</a><a href={DOCS}>Docs</a><a href={REPO} target="_blank" rel="noreferrer">GitHub <FiArrowUpRight aria-hidden="true" /></a>
        </div>
      </div>
      <div className="container footer-bottom"><span>Open-source programming language project.</span><span>Latest maintenance release: 2.4.0.1</span></div>
    </footer>
  );
}

export default function App() {
  return (
    <>
      <a className="skip-link" href="#main">Skip to content</a>
      <Header />
      <main id="main">
        <Hero />
        <ScrollReveal><Ecosystem /></ScrollReveal>
        <ScrollReveal><LanguageSection /></ScrollReveal>
        <ScrollReveal><DevelopmentSection /></ScrollReveal>
        <ScrollReveal><InstallSection /></ScrollReveal>
        <ScrollReveal><NextSteps /></ScrollReveal>
      </main>
      <ScrollReveal><Footer /></ScrollReveal>
    </>
  );
}
