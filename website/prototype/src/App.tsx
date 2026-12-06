import { useCallback, useEffect, useRef, useState, type CSSProperties, type RefObject } from 'react';
import { type PerformanceClock, type Piece } from './music.ts';
import { scoreMeasureAt } from './scene/scoreLayout.ts';
import { usePerformance } from './runtime/usePerformance.ts';
import { SpatialScene, views, type CameraView } from './scene/SpatialScene.tsx';
import type { Atmosphere } from './scene/Room.tsx';
import type { MotionReadiness } from './scene/Performer.tsx';
import type { SolverStudy } from './scene/completePerformerPose.ts';

const paths: Record<string, string> = {
  play: 'M8 5l11 7-11 7z', pause: 'M8 5v14M16 5v14',
  restart: 'M4 10a8 8 0 1 1 0 5M4 4v6h6',
  sound: 'M4 9h4l5-4v14l-5-4H4zM17 8a6 6 0 0 1 0 8M20 5a10 10 0 0 1 0 14',
  mute: 'M4 9h4l5-4v14l-5-4H4zM17 9l5 6M22 9l-5 6',
  close: 'M6 6l12 12M18 6L6 18', info: 'M12 11v6M12 7v.1M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0',
  sun: 'M12 2v2M12 20v2M2 12h2M20 12h2M5 5l1.5 1.5M17.5 17.5L19 19M5 19l1.5-1.5M17.5 6.5L19 5M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0',
  moon: 'M19 15A8 8 0 0 1 9 5a8 8 0 1 0 10 10z',
  score: 'M4 4h7a3 3 0 0 1 3 2v15a4 4 0 0 0-3-2H4zM14 6a3 3 0 0 1 3-2h3v15h-3a4 4 0 0 0-3 2M7 8h3M7 11h3M7 14h3',
  chevron: 'M8 10l4 4 4-4', keys: 'M3 5h18v14H3zM7 5v14M11 5v14M15 5v14M19 5v14M7 5v7M15 5v7',
};
function Icon({ name, filled = false }: { name: string; filled?: boolean }) {
  return <svg width="20" height="20" viewBox="0 0 24 24" fill={filled ? 'currentColor' : 'none'} stroke="currentColor"
    strokeWidth="1.35" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d={paths[name]} /></svg>;
}
const formatTime = (seconds: number) => Math.floor(Math.max(0, seconds) / 60) + ':' + String(Math.floor(Math.max(0, seconds)) % 60).padStart(2, '0');

function ScorePages({ piece, clock }: { piece: Piece; clock: RefObject<PerformanceClock> }) {
  const pages = useRef<HTMLDivElement>(null);
  const status = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    const frames = [...pages.current!.querySelectorAll<HTMLElement>('.score-measure')];
    let request = 0;
    let previous: number | undefined;
    const update = () => {
      const selected = scoreMeasureAt(piece, clock.current.time);
      if (selected?.measure.index !== previous) {
        previous = selected?.measure.index;
        frames.forEach((frame, index) => {
          frame.hidden = selected?.region.page !== index;
          if (!selected || frame.hidden) return;
          const { region, measure } = selected;
          Object.assign(frame.style, { left: `${region.x * 100}%`, top: `${region.y * 100}%`,
            width: `${region.width * 100}%`, height: `${region.height * 100}%` });
          frame.dataset.measure = String(measure.number);
          frame.dataset.occurrence = String(measure.occurrence);
        });
        if (status.current) status.current.textContent = selected
          ? `原谱第 ${selected.measure.number} 小节 · 演奏进度 ${selected.measure.index + 1} / ${piece.measures.length} 小节`
          : '原谱小节定位将在演奏开始后出现';
      }
      request = requestAnimationFrame(update);
    };
    update();
    return () => cancelAnimationFrame(request);
  }, [piece, clock]);
  return <><p ref={status} className="score-position" aria-live="polite">原谱小节定位将在演奏开始后出现</p>
    <div ref={pages} className="score-pages">{piece.scorePages?.map((page, index) => <figure key={page}>
      <img src={page} alt={piece.title + ' 原谱第 ' + (index + 1) + ' 页'} />
      <span className="score-measure" hidden aria-hidden="true" />
    </figure>)}</div></>;
}

export function App({ study }: { study?: SolverStudy } = {}) {
  const performance = usePerformance(study);
  const { piece, pieceIndex, playing, elapsed } = performance;
  const start = study?.range[0] ?? 0, end = study?.range[1] ?? piece.duration;
  const displayTime = (time: number) => study ? time.toFixed(3) + ' s' : formatTime(time);
  const [view, setView] = useState<CameraView>('audience');
  const [viewRevision, setViewRevision] = useState(0);
  const [atmosphere, setAtmosphere] = useState<Atmosphere>('warm');
  const [illuminate, setIlluminate] = useState(false);
  const [sceneReady, setSceneReady] = useState(false);
  const [motionStatus, setMotionStatus] = useState<MotionReadiness>();
  const currentMotion = motionStatus?.piece === piece ? motionStatus : undefined;
  const playbackReady = sceneReady && currentMotion?.ready === true;
  const onMotionChange = useCallback((status: MotionReadiness) => {
    if (!status.ready) { performance.suspend(); performance.restart(); }
    setMotionStatus(status);
  }, [performance.suspend, performance.restart]);
  const [libraryOpen, setLibraryOpen] = useState(false);
  const [dialog, setDialog] = useState<'about' | 'score' | null>(null);
  const [reducedMotion, setReducedMotion] = useState(() => matchMedia('(prefers-reduced-motion: reduce)').matches);
  const modal = useRef<HTMLDialogElement>(null);
  const libraryButton = useRef<HTMLButtonElement>(null);
  const onReadinessChange = useCallback((ready: boolean) => setSceneReady(ready), []);
  useEffect(() => {
    const query = matchMedia('(prefers-reduced-motion: reduce)');
    const change = () => setReducedMotion(query.matches);
    query.addEventListener('change', change); return () => query.removeEventListener('change', change);
  }, []);
  useEffect(() => { if (dialog) modal.current?.showModal(); else modal.current?.close(); }, [dialog]);
  useEffect(() => {
    const keydown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') { setLibraryOpen(false); if (libraryOpen) libraryButton.current?.focus(); return; }
      const target = event.target as HTMLElement | null;
      if (dialog || event.altKey || event.ctrlKey || event.metaKey || target?.closest('button,input,select,textarea,[contenteditable="true"]')) return;
      if (event.code === 'Space' && playbackReady) { event.preventDefault(); void performance.togglePlay(); }
    };
    window.addEventListener('keydown', keydown); return () => window.removeEventListener('keydown', keydown);
  }, [dialog, libraryOpen, performance.togglePlay, playbackReady]);
  const changeView = (next: CameraView) => { setView(next); setViewRevision((n) => n + 1); };
  return <main className={'recital-room ' + atmosphere} data-playing={playing} data-piece={piece.id} data-view={view}>
    <SpatialScene piece={piece} clock={performance.clock} view={view} viewRevision={viewRevision}
      atmosphere={atmosphere} reducedMotion={reducedMotion} illuminate={illuminate}
      onSuspend={performance.suspend} onReadinessChange={onReadinessChange} onMotionChange={onMotionChange} study={study} />
    <div className="edge-shade" aria-hidden="true" />
    <header className="room-header">
      <a href="./" className="wordmark" aria-label="HappyPianist 首页"><span className="brand-note">hp</span><span>HappyPianist<small>PRIVATE RECITAL</small></span></a>
      <div className="room-caption"><i />欣赏<span>THE RECITAL ROOM</span></div>
      <div className="header-actions">
        <button className="quiet-button" onClick={() => setAtmosphere(atmosphere === 'warm' ? 'night' : 'warm')}
          aria-label={atmosphere === 'warm' ? '切换夜间光线' : '切换日间光线'}><Icon name={atmosphere === 'warm' ? 'sun' : 'moon'} /><span>{atmosphere === 'warm' ? '日光' : '夜间'}</span></button>
        <button className="icon-button" aria-label="演奏与素材说明" onClick={() => setDialog('about')}><Icon name="info" /></button>
      </div>
    </header>
    <aside className="camera-tools" aria-label="观看视角">
      <span className="camera-label">VIEWPOINT</span>
      {views.map((option) => <button key={option.id} aria-label={option.label + '视角'} aria-pressed={view === option.id}
        onClick={() => changeView(option.id)}><span>{option.number}</span><strong>{option.label}</strong><i /></button>)}
    </aside>
    <section className="recital-title" aria-label="当前曲目">
      <span className="eyebrow">THE EVENING PROGRAMME</span>
      <h1>{piece.title}</h1><p>{piece.composer}<span>·</span>{piece.subtitle}</p>
    </section>
    <section className="player" aria-label="音乐播放">
      <div className="player-main">
        <button className="play-button" disabled={!playbackReady} aria-label={performance.loading ? '取消准备' : playing ? '暂停演奏' : '播放演奏'}
          aria-busy={performance.loading} onClick={() => performance.togglePlay()}>
          {performance.loading ? <span className="button-spinner" /> : <Icon name={playing ? 'pause' : 'play'} filled={!playing} />}
        </button>
        <button className="icon-button" aria-label="重新开始" title="重新开始" disabled={!playbackReady} onClick={performance.restart}><Icon name="restart" /></button>
        <div className="timeline">
          <div className="timeline-labels"><span>{!playbackReady ? '静态预览' : study ? playing ? '研究片段回放' : '研究片段' : performance.loading ? '正在准备采样音色' : playing ? elapsed < piece.leadInSeconds ? '演出准备' : currentMotion?.experimental ? '实验演奏' : '正在演奏' : elapsed >= piece.duration ? '演奏结束' : elapsed > 0 ? '已暂停' : '准备聆听'}</span><time>{displayTime(elapsed)}<b>/</b>{displayTime(end)}</time></div>
          <input type="range" disabled={!playbackReady} min={start} max={end} step="any" value={elapsed} aria-label="演奏进度"
            aria-valuetext={displayTime(elapsed) + ' / ' + displayTime(end)}
            style={{ '--progress': ((elapsed - start) / Math.max(.000001, end - start) * 100) + '%' } as CSSProperties}
            onChange={(event) => performance.seek(Number(event.target.value))} />
        </div>
        <label className="speed-select"><span className="sr-only">播放速度</span><select value={performance.rate} disabled={!playbackReady} aria-label="播放速度"
          onChange={(event) => performance.setRate(Number(event.target.value))}>{[0.5, 0.75, 1, 1.25].map((rate) => <option key={rate} value={rate}>{rate}×</option>)}</select></label>
        <button className="icon-button" disabled={!!study} aria-label={study ? '研究片段无声音' : performance.muted ? '开启声音' : '静音'} aria-pressed={performance.muted}
          onClick={() => performance.setMuted(!performance.muted)}><Icon name={performance.muted ? 'mute' : 'sound'} /></button>
        <span className="control-divider" />
        <button className="icon-button" aria-label="查看原谱" disabled={!piece.scorePages?.length} onClick={() => setDialog('score')}><Icon name="score" /></button>
        <button ref={libraryButton} className="quiet-button programme-button" aria-label="选择曲目" aria-expanded={libraryOpen}
          aria-controls="piece-list" onClick={() => setLibraryOpen(!libraryOpen)}>曲目<Icon name="chevron" /></button>
      </div>
      {sceneReady && (!playbackReady || currentMotion?.experimental) && <p className="audio-error" role="status">{currentMotion?.reason
        ?? '正在校验演奏轨道。'}</p>}
      {performance.audioError && <p className="audio-error" role="alert">{performance.audioError}</p>}
      {libraryOpen && <div id="piece-list" className="piece-list"><p className="eyebrow">演奏曲目</p>
        {performance.programs.map((item, index) => <button key={item.id} aria-pressed={index === pieceIndex} onClick={() => {
          performance.selectPiece(index); setLibraryOpen(false); libraryButton.current?.focus();
        }}><span>{String(index + 1).padStart(2, '0')}</span><span><strong>{item.title}</strong><small>{item.composer}</small></span><time>{formatTime(item.duration)}</time></button>)}
      </div>}
    </section>
    <footer className="room-footer"><span>拖动环视<span>·</span>滚轮靠近{playbackReady && <><span>·</span>空格播放 / 暂停</>}</span>
      <button className="quiet-button" aria-label="琴键提示" aria-pressed={illuminate} onClick={() => setIlluminate(!illuminate)}><Icon name="keys" />琴键提示</button></footer>
    <dialog ref={modal} aria-labelledby="recital-dialog-title" className={'recital-dialog ' + (dialog === 'score' ? 'score-dialog' : '')} onClose={() => setDialog(null)}
      onClick={(event) => { if (event.target === modal.current) setDialog(null); }}>
      <button className="icon-button dialog-close" aria-label="关闭" onClick={() => setDialog(null)}><Icon name="close" /></button>
      {dialog === 'score' ? <><p className="eyebrow">SOURCE SCORE</p><h2 id="recital-dialog-title">{piece.title}</h2><p>保留原谱排版，金色细框跟随当前小节。</p>
        <ScorePages piece={piece} clock={performance.clock} />
        {piece.scorePDF && <a className="source-link" href={piece.scorePDF} target="_blank" rel="noreferrer">打开原始 PDF ↗</a>}</>
        : <><p className="eyebrow">HAPPYPIANIST · R1</p><h2 id="recital-dialog-title">看见每一次触键。</h2><p>原生曲谱计划、采样声音与三维动作使用同一演奏时间。可以靠近双手、观察琴键与踏板，也可以停在任意位置。</p>
          <dl><dt>曲谱与声音</dt><dd>萨蒂《第一号吉姆诺佩蒂》的授权数字谱，搭配 Alexander Holm 的 Salamander Grand Piano V3 多力度采样（CC BY 3.0）。本版本经过起音修剪、时长截取与 AAC 转码。<a href="/assets/audio/salamander/ATTRIBUTION.md" target="_blank" rel="noreferrer">音色来源与修改说明 ↗</a></dd>
          <dt>人物与钢琴</dt><dd>Blender 人体基础网格经过坐姿、服装、双手与骨骼处理；钢琴由可复现的 Blender 源文件生成，88 个琴键拥有独立轴心。</dd>
          <dt>质量边界</dt><dd>这是用于核对动作、资产和空间呈现的浏览器实现。约束求解不等同真人动作捕捉；专业听评与 Vision Pro 真机验收仍需分别完成。</dd></dl>
          <button className="dialog-done" onClick={() => setDialog(null)}>回到音乐厅</button></>}
    </dialog>
  </main>;
}
