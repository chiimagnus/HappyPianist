import { Component, StrictMode, type ReactNode } from 'react';
import { createRoot } from 'react-dom/client';
import '../style.css';
import { App } from './App';

class PrototypeErrorBoundary extends Component<{ children: ReactNode }, { failed: boolean }> {
  state = { failed: false };
  static getDerivedStateFromError() { return { failed: true }; }
  render() {
    return this.state.failed
      ? <div id="load-error" className="load-error" role="alert"><strong>音乐室暂时无法打开</strong><p>请确认浏览器已开启硬件加速，然后重试。</p><button onClick={() => location.reload()}>重新加载</button></div>
      : this.props.children;
  }
}

const rootElement = document.querySelector<HTMLDivElement>('#app');

if (rootElement === null) {
  throw new Error('Missing #app root element');
}

createRoot(rootElement).render(
  <StrictMode>
    <PrototypeErrorBoundary><App /></PrototypeErrorBoundary>
  </StrictMode>,
);
