import { useEffect, useRef, useState, type CSSProperties } from 'react';
import { pieces, type Mode } from './music.ts';
import { usePerformance } from './runtime/usePerformance.ts';
import { SpatialScene, views, type CameraView } from './scene/SpatialScene.tsx';
import type { Atmosphere } from './scene/Room.tsx';

const modes: { id: Mode; title: string; english: string; subtitle: string }[] = [
  { id: 'listen', title: '欣赏', english: 'Listen', subtitle: '让音乐环绕你' },
  { id: 'learn', title: '学习', english: 'Learn', subtitle: '让每一步清晰' },
  { id: 'create', title: '共创', english: 'Create', subtitle: '让灵感有回应' },
];
const copy: Record<Mode, { number: string; eyebrow: string; title: string[]; description: string }> = {
  listen: { number: '01', eyebrow: 'THE LISTENING ROOM', title: ['安静下来，', '听见每一束光。'],
    description: '一架钢琴，一段只属于此刻的旋律。' },
  learn: { number: '02', eyebrow: 'A LITTLE CLOSER', title: ['靠近一点，', '让旋律变得清晰。'],
    description: '跟随左右手的光点，把一个乐句慢慢弹好。' },
  create: { number: '03', eyebrow: 'MUSIC, TOGETHER', title: ['你的一个音，', '我们的下一句。'],
    description: '轻触琴键，留一点空白，听见乐句的回应。' },
};
const iconPaths: Record<string, string> = {
  play: 'M8 5l11 7-11 7z', pause: 'M8 5v14M16 5v14',
  restart: 'M4 10a8 8 0 1 1 0 5M4 4v6h6',
  sound: 'M4 9h4l5-4v14l-5-4H4zM17 8a6 6 0 0 1 0 8M20 5a10 10 0 0 1 0 14',
  mute: 'M4 9h4l5-4v14l-5-4H4zM17 9l5 6M22 9l-5 6',
  chevron: 'M7 10l5 5 5-5',
  close: 'M6 6l12 12M18 6L6 18',
  sun: 'M12 2v2M12 20v2M2 12h2M20 12h2M5 5l1.5 1.5M17.5 17.5L19 19M5 19l1.5-1.5M17.5 6.5L19 5M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0',
  moon: 'M19 15A8 8 0 0 1 9 5a8 8 0 1 0 10 10z',
  info: 'M12 11v6M12 7v.1M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0',
  front: 'M4 7h16v11H4zM8 7v11M12 7v11M16 7v11',
  oblique: 'M3 10l13-5 5 4-13 6zM3 10v6l5 4 13-6V9M8 15v5',
  top: 'M5 4h14v16H5zM5 14h14M9 14v6M13 14v6M17 14v6',
  closeview: 'M4 9V4h5M15 4h5v5M20 15v5h-5M9 20H4v-5M9 9h6v6H9z',
};
function Icon({ name, filled = false }: { name: string; filled?: boolean }) {
  return <svg width="20" height="20" viewBox="0 0 24 24" fill={filled ? 'currentColor' : 'none'}
    stroke="currentColor" strokeWidth="1.4" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <path d={iconPaths[name]} />
  </svg>;
}
function duration(seconds: number) {
  const value = Math.max(0, Math.floor(seconds));
  return Math.floor(value / 60) + ':' + String(value % 60).padStart(2, '0');
}

export function App() {
  const performance = usePerformance();
  const { piece, pieceIndex, mode, playing, elapsed, phase } = performance;
  const [view, setView] = useState<CameraView>('oblique');
  const [viewRevision, setViewRevision] = useState(0);
  const [atmosphere, setAtmosphere] = useState<Atmosphere>('warm');
  const [libraryOpen, setLibraryOpen] = useState(false);
  const [helpOpen, setHelpOpen] = useState(false);
  const [reducedMotion, setReducedMotion] = useState(() =>
    window.matchMedia('(prefers-reduced-motion: reduce)').matches);
  const help = useRef<HTMLDialogElement>(null);
  const libraryButton = useRef<HTMLButtonElement>(null);
  const activeCopy = copy[mode];

  useEffect(() => {
    const query = window.matchMedia('(prefers-reduced-motion: reduce)');
    const update = () => setReducedMotion(query.matches);
    query.addEventListener('change', update);
    return () => query.removeEventListener('change', update);
  }, []);
  useEffect(() => {
    if (helpOpen) help.current?.showModal();
    else help.current?.close();
  }, [helpOpen]);
  useEffect(() => {
    const keydown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        if (libraryOpen) { setLibraryOpen(false); libraryButton.current?.focus(); }
        return;
      }
      const element = event.target as HTMLElement | null;
      if (helpOpen || event.altKey || event.metaKey || event.ctrlKey
        || element?.closest('button,input,select,textarea,[contenteditable="true"]')) return;
      if (event.code === 'Space') { event.preventDefault(); void performance.togglePlay(); }
    };
    window.addEventListener('keydown', keydown);
    return () => window.removeEventListener('keydown', keydown);
  }, [helpOpen, libraryOpen, performance.togglePlay]);

  function selectMode(next: Mode) {
    performance.setMode(next);
    setLibraryOpen(false);
    setView(next === 'learn' ? 'close' : 'oblique');
    setViewRevision((n) => n + 1);
  }
  function changeView(next: CameraView) {
    setView(next);
    setViewRevision((n) => n + 1);
  }

  return (
    <main className={'music-room mode-' + mode + ' atmosphere-' + atmosphere}
      data-mode={mode} data-playing={playing} data-piece={piece.id} data-phase={phase}>
      <SpatialScene piece={piece} mode={mode} clock={performance.clock} view={view}
        viewRevision={viewRevision} atmosphere={atmosphere} reducedMotion={reducedMotion}
        onNote={performance.playUserNote} onSuspend={performance.pause} />
      <div className="vignette" aria-hidden="true" />
      <header className="room-header">
        <a href="./" className="wordmark" aria-label="HappyPianist 首页">
          <span className="brand-note" aria-hidden="true">h<span>p</span></span>
          <span>HappyPianist<small>空间音乐室</small></span>
        </a>
        <div className="header-actions">
          <span className="prototype-label">SPATIAL STUDY <span>01</span></span>
          <button className="atmosphere-toggle" onClick={() => setAtmosphere(atmosphere === 'warm' ? 'night' : 'warm')}
            aria-label={atmosphere === 'warm' ? '切换月夜光线' : '切换暖昼光线'} title="切换空间光线">
            <Icon name={atmosphere === 'warm' ? 'sun' : 'moon'} />
            <span>{atmosphere === 'warm' ? '暖昼' : '月夜'}</span>
          </button>
          <button className="icon-button help-button" aria-label="操作与原型说明" onClick={() => setHelpOpen(true)}>
            <Icon name="info" />
          </button>
        </div>
      </header>

      <section className="room-story" key={mode} aria-labelledby="mode-heading">
        <p className="eyebrow"><span>{activeCopy.number}</span> {activeCopy.eyebrow}</p>
        <h1 id="mode-heading">{activeCopy.title[0]}<br />{activeCopy.title[1]}</h1>
        <p className="story-description">{activeCopy.description}</p>
        {mode === 'listen' && <div className="story-detail"><span className="fine-line" />PRIVATE RECITAL · 为此刻而奏</div>}
        {mode === 'learn' && <div className="learning-tools">
          <div className="hand-legend"><span><i className="left-hand" />左手</span><span><i className="right-hand" />右手</span></div>
          <p>第 {Math.floor(elapsed / (8 * 60 / piece.bpm)) + 1} 乐句 <span>· 音高示意</span></p>
          <div className="speed-control" role="group" aria-label="练习速度">
            {[0.5, 0.75, 1].map((speed) => <button key={speed} aria-pressed={performance.rate === speed}
              onClick={() => performance.setRate(speed)}>{speed}×</button>)}
          </div>
          <button className="text-button" onClick={() => {
            const span = 8 * 60 / piece.bpm;
            performance.seek(Math.floor(elapsed / span) * span);
          }}>回到本句起点 <span>↗</span></button>
        </div>}
        {mode === 'create' && <div className="creation-tools">
          <p className={'response-status ' + (phase === 'responding' ? 'is-responding' : '')}
            role="status"><i />{phase === 'responding' ? '陪伴者正在回应' : '轮到你，轻触一个琴键'}</p>
          <div className="note-buttons" role="group" aria-label="试弹琴键">
            {[[60, 'C'], [64, 'E'], [67, 'G'], [72, 'C′']].map(([midi, label]) =>
              <button key={midi} aria-label={'弹奏 ' + label}
                onClick={() => performance.playUserNote(Number(midi))}>{label}</button>)}
          </div>
          <small>预设乐句回应</small>
        </div>}
      </section>

      <aside className="camera-tools" aria-label="观看视角">
        <p>视角</p>
        {views.map((option) => <button key={option.id} aria-label={option.label + '视角'}
          aria-pressed={view === option.id} onClick={() => changeView(option.id)}>
          <Icon name={option.id === 'close' ? 'closeview' : option.id} />
          <span>{option.label}</span>
        </button>)}
      </aside>

      <section className="player" aria-label="音乐播放">
        <div className="piece-heading">
          <button ref={libraryButton} className="piece-picker" aria-label="选择曲目"
            aria-expanded={libraryOpen} aria-controls="piece-list" onClick={() => setLibraryOpen(!libraryOpen)}>
            <span className="piece-index">{String(pieceIndex + 1).padStart(2, '0')}<i /></span>
            <span><strong>{piece.title}</strong><small>{piece.subtitle} <span>· {piece.key}</span></small></span>
            <Icon name="chevron" />
          </button>
          <span className="piece-tag">原创短篇</span>
        </div>
        {libraryOpen && <div className="piece-list glass" id="piece-list">
          <p>今 日 曲 目</p>
          {pieces.map((track, index) => <button key={track.id} aria-pressed={index === pieceIndex}
            onClick={() => {
              performance.selectPiece(index); setLibraryOpen(false); libraryButton.current?.focus();
            }}>
            <span className="track-number">{String(index + 1).padStart(2, '0')}</span>
            <span><strong>{track.title}</strong><small>{track.subtitle}</small></span>
            <span className="track-duration">{duration(track.duration)}</span>
          </button>)}
        </div>}
        <div className="transport">
          <button className="play-button" aria-label={playing ? '暂停演奏' : '播放演奏'}
            onClick={() => performance.togglePlay()}><Icon name={playing ? 'pause' : 'play'} filled={!playing} /></button>
          <button className="icon-button" aria-label="重新开始" title="重新开始" onClick={performance.restart}><Icon name="restart" /></button>
          <div className="timeline">
            <input type="range" min="0" max={piece.duration} step="0.05" value={elapsed}
              aria-label="演奏进度" aria-valuetext={duration(elapsed) + ' / ' + duration(piece.duration)}
              style={{ '--progress': (elapsed / piece.duration * 100) + '%' } as CSSProperties}
              onChange={(event) => performance.seek(Number(event.target.value))} />
            <div><time>{duration(elapsed)}</time><span>{playing ? '正在演奏' : mode === 'create' && phase === 'responding' ? '乐句回应' : elapsed >= piece.duration ? '演奏结束' : '准备聆听'}</span><time>{duration(piece.duration)}</time></div>
          </div>
          <button className="icon-button" aria-label={performance.muted ? '开启声音' : '静音'}
            aria-pressed={performance.muted} onClick={() => performance.setMuted(!performance.muted)}>
            <Icon name={performance.muted ? 'mute' : 'sound'} />
          </button>
        </div>
        {performance.audioError && <p className="audio-error" role="alert">{performance.audioError}</p>}
      </section>

      <nav className="mode-dock glass" aria-label="空间模式">
        {modes.map((option) => <button key={option.id} className={'mode-button ' + (mode === option.id ? 'active' : '')}
          aria-pressed={mode === option.id} onClick={() => selectMode(option.id)}>
          <span className={'mode-orbit orbit-' + option.id} aria-hidden="true"><i /><b /></span>
          <span className="mode-text"><strong>{option.title}<small>{option.english}</small></strong><span>{option.subtitle}</span></span>
        </button>)}
      </nav>
      <footer className="room-footer"><span>拖动环视 <i /> 滚轮靠近 <i /> 右键平移</span><span>耳机，让空间更近一点</span></footer>

      <dialog ref={help} className="help-dialog glass" onClose={() => setHelpOpen(false)}
        onClick={(event) => { if (event.target === help.current) setHelpOpen(false); }}>
        <button className="icon-button dialog-close" aria-label="关闭说明" onClick={() => setHelpOpen(false)}><Icon name="close" /></button>
        <p className="eyebrow">HAPPYPIANIST · SPATIAL STUDY</p>
        <h2>在音乐里，找到自己的位置。</h2>
        <p>欣赏完整演奏；学习时放慢速度、跟随左右手提示；共创时点击琴键，听一段回应。</p>
        <dl>
          <dt>环视与靠近</dt><dd>拖动旋转，滚轮缩放，右键拖动平移。也可使用右侧四个预设镜头。</dd>
          <dt>播放</dt><dd>点击播放或按空格键。切换模式、曲目或离开页面会暂停；返回后手动继续。</dd>
          <dt>关于这一版</dt><dd>浏览器空间设计原型。三首原创短篇使用本地合成音；光点表示手位，谱带仅作音高示意。共创为预设回应，尚未接入真实 AI、手部追踪或学习评价。</dd>
        </dl>
        <button className="dialog-done" onClick={() => setHelpOpen(false)}>回到音乐室</button>
      </dialog>
    </main>
  );
}
