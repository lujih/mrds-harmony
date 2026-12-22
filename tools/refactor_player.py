# -*- coding: utf-8 -*-
"""Refactor PlayerPage onto PlayerEngine abstraction."""
import io

p = r"E:\workspace\mrds\MrdsApp\entry\src\main\ets\pages\PlayerPage.ets"
s = io.open(p, encoding="utf-8").read()


def cut(start_marker: str, end_marker: str, new_text: str) -> None:
    global s
    a = s.find(start_marker)
    b = s.find(end_marker)
    assert a > 0 and b > a, f"marker missing: {start_marker[:40]}"
    s = s[:a] + new_text + s[b:]


s = s.replace("import { audio } from '@kit.AudioKit';\n", "")
s = s.replace("import { media } from '@kit.MediaKit';\n",
              "import { AvPlayerEngine, PlayerEngine, PlayerEvents } from '../media/PlayerEngine';\n")
s = s.replace("  private player: media.AVPlayer | null = null;",
              "  private engine: PlayerEngine | null = null;")

cut("  private async setup(): Promise<void> {", "  private async teardown(): Promise<void> {", """  private async setup(): Promise<void> {
    if (this.engine !== null || this.url.length === 0 || this.surfaceId.length === 0) {
      return;
    }
    let engineRef: PlayerEngine | null = null;
    const events: PlayerEvents = {
      onPrepared: (duration: number) => {
        this.prepared = true;
        this.retries = 0;
        this.duration = duration;
        this.applyFit();
        const resume: number = Store.resumeOf(this.videoId);
        if (resume > 3000 && resume < this.duration - 5000) {
          if (engineRef !== null) {
            engineRef.seek(resume);
          }
          this.toast('已为你续播到 ' + this.timeText(resume));
        }
        if (engineRef !== null) {
          engineRef.play();
        }
      },
      onPlaying: () => {
        this.playing = true;
        this.completed = false;
        this.scheduleHide();
      },
      onPaused: () => {
        this.playing = false;
        this.showCtrl = true;
      },
      onCompleted: () => {
        this.playing = false;
        this.completed = true;
        this.posMs = 0;
        this.showCtrl = true;
      },
      onTime: (ms: number) => {
        this.posMs = ms;
        if (ms - this.lastSaved > 10000) {
          this.lastSaved = ms;
          Store.saveResume(this.videoId, ms);
        }
      },
      onDuration: (duration: number) => {
        this.duration = duration;
      },
      onBuffered: (percent: number) => {
        this.buffered = percent;
      },
      onBuffering: (active: boolean) => {
        this.buffering = active;
      },
      onInterrupt: () => {
        if (this.playing && engineRef !== null) {
          engineRef.pause();
        }
      },
      onError: (message: string) => {
        console.warn('player error: ' + message + ' retry=' + this.retries.toString());
        if (this.retries < 2) {
          this.retries++;
          this.buffering = true;
          this.teardown().then(() => {
            setTimeout(() => {
              this.setup();
            }, 400);
          });
        } else {
          this.buffering = false;
          this.error = '播放失败：' + message;
          Diag.playerError(message);
        }
      }
    };
    try {
      const engine: AvPlayerEngine = new AvPlayerEngine(events);
      engineRef = engine;
      this.engine = engine;
      await engine.attach(this.surfaceId);
      await engine.load(this.url);
    } catch (e) {
      const err = e as Error;
      this.error = '播放器初始化失败：' + err.message;
      this.engine = null;
    }
  }

""")

cut("  private async teardown(): Promise<void> {", "  private persistPosition(): void {", """  private async teardown(): Promise<void> {
    const engine: PlayerEngine | null = this.engine;
    this.engine = null;
    if (engine !== null) {
      await engine.release();
    }
  }

""")

cut("  private persistPosition(): void {", "  private applyFit(): void {", """  private persistPosition(): void {
    if (this.posMs > 3000 && this.duration > 0 && this.posMs < this.duration - 3000) {
      Store.saveResume(this.videoId, this.posMs);
    }
  }

""")

cut("  private applyFit(): void {", "  private togglePlay(): void {", """  private applyFit(): void {
    if (this.engine !== null) {
      this.engine.setScaleMode(this.fitMode);
    }
  }

""")

cut("  private togglePlay(): void {", "  private seekTo(ms: number): void {", """  private togglePlay(): void {
    const engine: PlayerEngine | null = this.engine;
    if (engine === null) {
      return;
    }
    if (this.playing) {
      engine.pause();
    } else {
      if (this.completed) {
        this.completed = false;
        engine.seek(0);
      }
      engine.play();
    }
    this.scheduleHide();
  }

""")

cut("  private seekTo(ms: number): void {", "  private seekBy(delta: number): void {", """  private seekTo(ms: number): void {
    const engine: PlayerEngine | null = this.engine;
    if (engine === null || !this.prepared) {
      return;
    }
    const target: number = Math.max(0, Math.min(ms, Math.max(0, this.duration - 1000)));
    engine.seek(target);
    this.completed = false;
    this.posMs = target;
  }

""")

cut("  private setSpeed(speed: number): void {", "  private startTempSpeed(): void {", """  private setSpeed(speed: number): void {
    const engine: PlayerEngine | null = this.engine;
    if (engine === null) {
      return;
    }
    engine.setSpeed(speed);
    this.speed = speed;
    this.showSpeed = false;
    this.toast(speed.toString() + 'x');
    this.scheduleHide();
  }

""")

cut("  private startTempSpeed(): void {", "  private endTempSpeed(): void {", """  private startTempSpeed(): void {
    const engine: PlayerEngine | null = this.engine;
    if (engine === null || !this.playing) {
      return;
    }
    this.tempSpeed = true;
    this.prevSpeed = this.speed;
    engine.setSpeed(2);
    this.osd = '2x 快进中';
  }

""")

cut("  private endTempSpeed(): void {", "  private toggleFit(): void {", """  private endTempSpeed(): void {
    const engine: PlayerEngine | null = this.engine;
    if (!this.tempSpeed || engine === null) {
      return;
    }
    this.tempSpeed = false;
    engine.setSpeed(this.prevSpeed);
    this.osd = '';
  }

""")

io.open(p, "w", encoding="utf-8").write(s)
print("player page refactored onto PlayerEngine")
