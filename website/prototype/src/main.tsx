import { Component, StrictMode, type ReactNode } from 'react';
import { createRoot } from 'react-dom/client';
import '../style.css';
import { App } from './App';
import type { SolverStudy } from './scene/completePerformerPose.ts';
import pianoManifest from '../public/assets/r1/piano-manifest.json';

class PrototypeErrorBoundary extends Component<{ children: ReactNode }, { failed: boolean }> {
  state = { failed: false, detail: '' };
  static getDerivedStateFromError(error: unknown) { return { failed: true, detail: String(error) }; }
  render() {
    return this.state.failed
      ? <div id="load-error" className="load-error" role="alert"><strong>音乐室暂时无法打开</strong><p>素材加载或三维初始化失败。请确认本地服务正常，然后重新加载。</p>{import.meta.env.DEV && <p>{this.state.detail}</p>}<button onClick={() => location.reload()}>重新加载</button></div>
      : this.props.children;
  }
}

const rootElement = document.querySelector<HTMLDivElement>('#app');

if (rootElement === null) {
  throw new Error('Missing #app root element');
}

const root = createRoot(rootElement);
async function mount() {
  let study: SolverStudy | undefined;
  if (import.meta.env.DEV) {
    const response = await fetch('/assets/r1/recital-motion.json', { cache: 'no-store' });
    if (!response.ok) throw new Error('研究轨道读取失败');
    const data = await response.json();
    if (data.kind === 'whole-body-study') {
      study = data as SolverStudy;
      if (study.hashes.piano !== pianoManifest.sha256 || study.frames.length < 2
        || study.frames[0].time !== study.range[0] || study.frames.at(-1)!.time !== study.range[1])
        throw new Error('研究片段输入不一致');
    }
  }
  root.render(<StrictMode><PrototypeErrorBoundary><App study={study} /></PrototypeErrorBoundary></StrictMode>);
}
void mount().catch(() => root.render(<div id="load-error" role="alert">研究数据无法读取，请重新加载。</div>));
