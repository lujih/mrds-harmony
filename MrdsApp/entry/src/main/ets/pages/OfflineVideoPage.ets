import { HdsNavDestination } from '@kit.UIDesignKit';
import { AmbientGlow, GlassPanel, RoundBackButton } from '../view/LightChrome';
import { SettingsSwitchPill } from '../view/SettingsSwitchPill';
import { C, Light, T } from '../common/Theme';
import { VideoDownload, VideoDownloadService } from '../service/VideoDownloadService';
import { DownloadProgressView } from '../view/DownloadProgressView';
import { SiteService } from '../service/SiteService';
import { Nav } from '../service/Nav';
import { PlayerParams } from '../model/Nav';
import { Layout } from '../common/Layout';
import { SymIcon } from '../view/SymIcon';

/** 行间细线：与设置页同一套光感令牌。 */
const OFFLINE_ROW_DIVIDER: string = Light.hairline;

/**
 * 离线视频管理子页面：Wi-Fi 策略、下载任务列表与清理集中在一处，
 * 设置页只保留一个摘要入口，避免把长列表塞进设置滚动区。
 */
@Component
export struct OfflineVideoPage {
  @StorageProp('topAvoid') topAvoid: number = 0;
  @StorageProp('downloadRev') downloadRev: number = 0;
  @StorageProp('downloadWifiOnly') downloadWifiOnly: boolean = true;
  @StorageProp('videoDownloadSupported') videoDownloadSupported: boolean = false;
  /** 当前按下的行 key；触摸生命周期显式清零，避免按压覆膜滞留。 */
  @State pressedRow: string = '';
  /** 当前筛选：all | active | completed | failed */
  @State filter: string = 'all';
  @State sidePad: number = 0;

  aboutToAppear(): void {
    this.downloadRev = AppStorage.get<number>('downloadRev') ?? 0;
  }

  private topInset(): number {
    return this.getUIContext().px2vp(this.topAvoid);
  }

  /** 读取响应式 revision，确保服务发布进度后摘要与列表跟着刷新。 */
  private downloadItems(): VideoDownload[] {
    if (this.downloadRev < 0) {
      return [];
    }
    const all: VideoDownload[] = VideoDownloadService.list().slice(0);
    const items: VideoDownload[] = [];
    for (let i = 0; i < all.length; i++) {
      const t: VideoDownload = all[i];
      const active: boolean = t.status === 'running' || t.status === 'queued' || t.status === 'paused';
      if (this.filter === 'all' ||
        (this.filter === 'active' && active) ||
        (this.filter === 'completed' && t.status === 'completed') ||
        (this.filter === 'failed' && t.status === 'failed')) {
        items.push(t);
      }
    }
    items.sort((a: VideoDownload, b: VideoDownload): number => {
      const ra: number = this.statusRank(a);
      const rb: number = this.statusRank(b);
      return ra !== rb ? ra - rb : b.updatedAt - a.updatedAt;
    });
    return items;
  }

  private filterCount(key: string): number {
    let n: number = 0;
    const all: VideoDownload[] = VideoDownloadService.list();
    for (let i = 0; i < all.length; i++) {
      const t: VideoDownload = all[i];
      const active: boolean = t.status === 'running' || t.status === 'queued' || t.status === 'paused';
      if (key === 'all' || (key === 'active' && active) ||
        (key === 'completed' && t.status === 'completed') || (key === 'failed' && t.status === 'failed')) {
        n++;
      }
    }
    return n;
  }

  private hasStatus(status: string): boolean {
    const all: VideoDownload[] = VideoDownloadService.list();
    for (let i = 0; i < all.length; i++) {
      if (all[i].status === status) {
        return true;
      }
    }
    return false;
  }

  private storagePercent(): number {
    const used: number = VideoDownloadService.totalBytes();
    return Math.min(100, Math.round(used * 100 / VideoDownloadService.STORAGE_SOFT_LIMIT_BYTES));
  }

  private async cleanupOrphans(): Promise<void> {
    try {
      const bytes: number = await VideoDownloadService.cleanupOrphans();
      this.toast(bytes > 0 ? '已清理残留文件 ' + VideoDownloadService.formatBytes(bytes) : '没有发现可清理的残留文件', 1800);
    } catch (e) {
      this.toast('清理残留文件失败，请稍后重试', 1800);
    }
  }

  private statusRank(task: VideoDownload): number {
    if (task.status === 'running') {
      return 0;
    }
    if (task.status === 'queued') {
      return 1;
    }
    if (task.status === 'paused') {
      return 2;
    }
    if (task.status === 'failed') {
      return 3;
    }
    return 4;
  }

  private async openTask(task: VideoDownload): Promise<void> {
    if (task.status !== 'completed') {
      return;
    }
    if (!(await VideoDownloadService.keyReadyOfAsync(task.itemId, task.videoIndex))) {
      this.toast('离线密钥缺失，请重新下载', 2000);
      return;
    }
    const playlist: string = await VideoDownloadService.playlistOfAsync(task.itemId, task.videoIndex);
    if (playlist.length === 0) {
      this.toast('离线视频文件不可用，请重新下载', 2000);
      return;
    }
    const params: PlayerParams = new PlayerParams();
    params.videoDir = playlist;
    params.url = '';
    params.title = this.taskTitle(task);
    params.id = task.itemId;
    params.resumeId = task.videoIndex > 0 ? task.itemId + '#' + task.videoIndex.toString() : task.itemId;
    params.startMs = 0;
    Nav.push('player', params);
  }

  private async confirmRemove(task: VideoDownload): Promise<void> {
    try {
      const res = await this.getUIContext().getPromptAction().showDialog({
        title: '删除离线视频',
        message: '将删除「' + this.taskTitle(task) + '」的本地文件，不可恢复。',
        buttons: [
          { text: '取消', color: C.muted },
          { text: '删除', color: C.flame }
        ]
      });
      if (res.index !== 1) {
        return;
      }
    } catch (e) {
      return;
    }
    VideoDownloadService.remove(task.itemId, task.videoIndex);
    this.toast('已删除离线视频', 1600);
  }

  /** 批量清除已完成视频：与单条删除、设置页清理保持同一条确认规则。 */
  private async confirmClearCompleted(): Promise<void> {
    try {
      const res = await this.getUIContext().getPromptAction().showDialog({
        title: '清除已完成的离线视频',
        message: '将删除全部已完成的离线视频，不可恢复；不影响图文缓存、下载中或失败的视频。',
        buttons: [
          { text: '取消', color: C.muted },
          { text: '清除', color: C.flame }
        ]
      });
      if (res.index !== 1) {
        return;
      }
    } catch (e) {
      return;
    }
    const n: number = VideoDownloadService.clearCompleted();
    this.toast('已清除 ' + n.toString() + ' 个离线视频', 1600);
  }

  private summary(): string {
    if (!this.videoDownloadSupported) {
      return '当前系统仅支持图文离线缓存';
    }
    const n: number = VideoDownloadService.count();
    const active: number = VideoDownloadService.activeCount();
    const bytes: string = VideoDownloadService.formatBytes(VideoDownloadService.totalBytes());
    return active > 0 ? (n.toString() + ' 个已缓存 · ' + active.toString() + ' 项待处理 · ' + bytes) :
      (n.toString() + ' 个已缓存 · ' + bytes);
  }

  private actionLabel(task: VideoDownload): string {
    if (task.status === 'running') {
      return '暂停';
    }
    if (task.status === 'paused') {
      return '继续';
    }
    if (task.status === 'failed') {
      return '重试';
    }
    if (task.status === 'queued') {
      return '取消';
    }
    return '删除';
  }

  private async onTaskAction(task: VideoDownload): Promise<void> {
    if (task.status === 'running') {
      VideoDownloadService.pause(task.itemId, task.videoIndex);
    } else if (task.status === 'paused') {
      VideoDownloadService.resume(task.itemId, task.videoIndex);
    } else if (task.status === 'failed') {
      // 失败任务可能持有已过期的签名地址：重试前重新拉取详情，换取新的 m3u8。
      let freshUrl: string = '';
      if (this.isArchiveId(task.itemId)) {
        try {
          const detail = await SiteService.loadDetail(SiteService.resolvedBase() + '/archives/' + task.itemId);
          freshUrl = detail.videoUrls.length > task.videoIndex ?
            detail.videoUrls[task.videoIndex] : (task.videoIndex === 0 ? detail.videoUrl : '');
        } catch (e) {
          freshUrl = '';
        }
      }
      VideoDownloadService.retry(task.itemId, freshUrl, task.videoIndex);
    } else if (task.status === 'queued') {
      VideoDownloadService.remove(task.itemId, task.videoIndex);
      this.toast(VideoDownloadService.getLastMessage(), 1600);
      return;
    } else {
      await this.confirmRemove(task);
      return;
    }
    this.toast(VideoDownloadService.getLastMessage(), 1600);
  }

  private isArchiveId(id: string): boolean {
    if (id.length === 0) {
      return false;
    }
    for (let i = 0; i < id.length; i++) {
      const c: string = id.charAt(i);
      if (c < '0' || c > '9') {
        return false;
      }
    }
    return true;
  }

  /** 多视频内容的离线行要标明是哪一段，单视频保持原标题。 */
  private taskTitle(task: VideoDownload): string {
    const base: string = task.title.length > 0 ? task.title : '未命名视频';
    return task.videoTotal > 1 ? base + ' · 视频 ' + (task.videoIndex + 1).toString() : base;
  }

  private toast(message: string, duration: number): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: duration });
    } catch (e) {
    }
  }

  private trackRowPress(key: string, event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      this.pressedRow = key;
    } else if (event.type === TouchType.Move || event.type === TouchType.Up || event.type === TouchType.Cancel) {
      if (this.pressedRow.length > 0) {
        this.pressedRow = '';
      }
    }
  }

  private releaseRowPress(): void {
    if (this.pressedRow.length > 0) {
      this.pressedRow = '';
    }
  }

  build() {
    HdsNavDestination() {
      Stack() {
        AmbientGlow()

        Column() {
          this.topBar()

          Scroll() {
            Column() {
              if (!this.videoDownloadSupported) {
                Column() {
                  GlassPanel({ radius: 24 }) {
                    this.emptyState('当前离线视频不可用', '当前系统低于 HarmonyOS 7，视频离线下载不可用；图文离线缓存不受影响。')
                  }
                }
                .width('100%')
                .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, top: 10 })
              } else if (VideoDownloadService.list().length === 0) {
                Column() {
                  GlassPanel({ radius: 24 }) {
                    this.emptyState('还没有离线视频', '在详情页点「缓存到本机」，下载完成后可离线播放。')
                  }
                }
                .width('100%')
                .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, top: 10 })
              } else {
                this.overviewCard()
                this.controlCard()

                Row() {
                  Text('离线任务')
                    .fontSize(C.fsLead)
                    .fontWeight(700)
                    .fontColor(C.paper)
                    .maxLines(1)
                  Blank()
                  Text('共 ' + VideoDownloadService.list().length.toString() + ' 项')
                    .fontSize(C.fsSub)
                    .fontColor(C.muted)
                    .maxLines(1)
                }
                .width('100%')
                .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, top: 26, bottom: 10 })

                Row({ space: 8 }) {
                  this.filterChip('全部', 'all')
                  this.filterChip('下载中', 'active')
                  this.filterChip('已完成', 'completed')
                  this.filterChip('失败', 'failed')
                }
                .width('100%')
                .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, bottom: 12 })

                if (this.downloadItems().length === 0) {
                  Column() {
                    GlassPanel({ radius: 24 }) {
                      this.emptyState('当前筛选下暂无任务', '切换到「全部」查看其它离线视频。')
                    }
                  }
                  .width('100%')
                  .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })
                } else {
                  Column() {
                    ForEach(this.downloadItems(), (task: VideoDownload) => {
                      this.taskRow(task)
                    }, (task: VideoDownload) => task.itemId + '#' + task.videoIndex.toString() + ':' +
                      task.status + ':' + Math.round(task.progress * 1000).toString() + ':' +
                      Math.round(task.speedBps).toString() + ':' + Math.round(task.size).toString())
                  }
                  .width('100%')
                  .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad })
                }

                if (VideoDownloadService.count() > 0) {
                  Column() {
                    GlassPanel({ radius: 24 }) {
                      Column() {
                        this.plainRow('清除已完成的离线视频',
                          () => '释放本地存储 · 不影响图文缓存',
                          () => '清除',
                          true,
                          false,
                          () => {
                            this.confirmClearCompleted();
                          })
                      }
                      .width('100%')
                    }
                  }
                  .width('100%')
                  .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, top: 4 })
                }
              }

              Text('离线视频只保存在应用内，卸载应用或清除数据会一并删除；下载与播放不会把文件导出到公共目录。')
                .fontSize(C.fsSub)
                .lineHeight(19)
                .fontColor(C.faint)
                .width('100%')
                .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, top: 20, bottom: 4 })
            }
            .width('100%')
            .padding({ top: 10, bottom: 32 })
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .align(Alignment.Top)
          .edgeEffect(EdgeEffect.Spring)
        }
        .width('100%')
        .height('100%')
      }
      .width('100%')
      .height('100%')
      .backgroundColor(C.ground)
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const width: number = Number(newArea.width);
        if (width > 0) {
          this.sidePad = Layout.readSidePad(width);
        }
      })
    }
    .hideTitleBar(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
  }

  // ======================= 顶栏 =======================

  @Builder
  topBar() {
    Row({ space: 12 }) {
      RoundBackButton({
        onTap: () => {
          Nav.pop();
        }
      })

      Text('离线视频')
        .fontSize(C.fsHero)
        .fontWeight(800)
        .letterSpacing(T.trackTitle)
        .fontColor(C.paper)
        .maxLines(1)
        .layoutWeight(1)

      Text(VideoDownloadService.list().length.toString() + ' 项')
        .fontSize(C.fsSub)
        .fontWeight(700)
        .fontFeature('"tnum" 1')
        .fontColor(C.muted)
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .backgroundColor(Light.glass)
        .border({ width: 1, color: Light.glassLine })
        .borderRadius(C.pill)
        .maxLines(1)
        .accessibilityText('离线视频 ' + VideoDownloadService.list().length.toString() + ' 项')
    }
    .width('100%')
    .height(60 + this.topInset())
    .padding({ left: 16 + this.sidePad, right: C.pageH + this.sidePad, top: this.topInset() })
    .backgroundColor(Light.glassStrong)
    .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
    .border({ width: { bottom: 1 }, color: { bottom: Light.glassLine } })
  }

  // ======================= 概述与操作 =======================

  @Builder
  overviewCard() {
    Column() {
      GlassPanel({ radius: 24 }) {
        Column({ space: 12 }) {
          Row() {
            Column({ space: 4 }) {
              Text('已缓存')
                .fontSize(C.fsSub)
                .fontWeight(700)
                .fontColor(C.muted)
                .maxLines(1)
              Row({ space: 8 }) {
                Text(VideoDownloadService.count().toString())
                  .fontSize(C.fsMasthead)
                  .fontWeight(800)
                  .fontColor(C.paper)
                  .fontFeature('"tnum" 1')
                  .maxLines(1)
                Text('个视频')
                  .fontSize(C.fsSub)
                  .fontColor(C.muted)
                  .padding({ bottom: 5 })
                  .maxLines(1)
              }
              .alignItems(VerticalAlign.Bottom)
            }
            .alignItems(HorizontalAlign.Start)

            Blank()

            Text('任务 ' + VideoDownloadService.list().length.toString() + ' / ' +
              VideoDownloadService.MAX_TASKS.toString())
              .fontSize(C.fsSub)
              .fontWeight(600)
              .fontColor(C.muted)
              .fontFeature('"tnum" 1')
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .backgroundColor(Light.glass)
              .border({ width: 1, color: Light.glassLine })
              .borderRadius(C.pill)
              .maxLines(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)

          Column({ space: 8 }) {
            Row() {
              Text('本地占用')
                .fontSize(C.fsSub)
                .fontColor(C.muted)
                .maxLines(1)
              Blank()
              Text(VideoDownloadService.formatBytes(VideoDownloadService.totalBytes()) + ' / ' +
                VideoDownloadService.formatBytes(VideoDownloadService.STORAGE_SOFT_LIMIT_BYTES) + ' 软上限')
                .fontSize(C.fsSub)
                .fontWeight(600)
                .fontColor(C.paperSoft)
                .fontFeature('"tnum" 1')
                .maxLines(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Progress({ value: this.storagePercent(), total: 100, type: ProgressType.Linear })
              .width('100%')
              .height(6)
              .color(C.flame)
              .backgroundColor(Light.hairline)
              .borderRadius(C.pill)
          }
          .width('100%')
        }
        .width('100%')
        .padding(18)
      }
    }
    .width('100%')
    .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, top: 6 })
  }

  @Builder
  controlCard() {
    Column() {
      GlassPanel({ radius: 24 }) {
        Column() {
          this.switchRow('仅 Wi-Fi 下载',
            () => this.downloadWifiOnly ? '默认开启 · 蜂窝网络下不消耗流量' : '已关闭 · 允许使用蜂窝流量继续下载',
            () => this.downloadWifiOnly,
            false,
            () => {
              const next: boolean = !this.downloadWifiOnly;
              if (VideoDownloadService.setWifiOnly(next)) {
                this.toast(next ? '已开启仅 Wi-Fi 下载' : '已允许蜂窝网络下载', 1600);
              } else {
                this.toast(VideoDownloadService.getLastMessage(), 2200);
              }
            })
          Column() {
            Row()
              .width('100%')
              .height(1)
              .backgroundColor(OFFLINE_ROW_DIVIDER)
          }
          .width('100%')
          .padding({ left: 18, right: 18 })

          Row({ space: 8 }) {
            this.bulkAction('暂停全部', this.hasStatus('running'), false, () => {
              VideoDownloadService.pauseAll();
              this.toast(VideoDownloadService.getLastMessage(), 1600);
            })
            this.bulkAction('继续全部', this.hasStatus('paused') || this.hasStatus('queued'), false, () => {
              VideoDownloadService.resumeAll();
              this.toast(VideoDownloadService.getLastMessage(), 1600);
            })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12 })

          Row({ space: 8 }) {
            this.bulkAction('清理失败', this.hasStatus('failed'), true, () => {
              VideoDownloadService.clearFailed();
              this.toast(VideoDownloadService.getLastMessage(), 1600);
            })
            this.bulkAction('清理残留', true, false, () => {
              this.cleanupOrphans();
            })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 8, bottom: 14 })
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding({ left: C.pageH + this.sidePad, right: C.pageH + this.sidePad, top: 12 })
  }

  @Builder
  emptyState(title: string, sub: string) {
    Column({ space: 10 }) {
      Stack() {
        SymIcon({ glyph: $r('sys.symbol.chevron_down'), glyphSize: 24, glyphColor: C.flameSoft, glyphWeight: 600 })
      }
      .width(54)
      .height(54)
      .backgroundColor(C.surface)
      .border({ width: 1, color: C.line })
      .borderRadius(C.pill)

      Text(title)
        .fontSize(C.fsLead)
        .fontWeight(700)
        .fontColor(C.paper)
        .maxLines(2)
        .textAlign(TextAlign.Center)
      Text(sub)
        .fontSize(C.fsSub)
        .fontColor(C.muted)
        .lineHeight(20)
        .textAlign(TextAlign.Center)
        .maxLines(3)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 22, right: 22, top: 28, bottom: 28 })
  }

  // ======================= 行与任务卡 =======================

  @Builder
  plainRow(title: string, subOf: () => string, actionOf: () => string, danger: boolean, topLine: boolean,
    onTap: () => void) {
    Column() {
      if (topLine) {
        Column() {
          Row()
            .width('100%')
            .height(1)
            .backgroundColor(OFFLINE_ROW_DIVIDER)
        }
        .width('100%')
        .padding({ left: 18, right: 18 })
      }

      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text(title)
            .fontSize(C.fsBody)
            .fontWeight(600)
            .fontColor(C.paper)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(subOf())
            .fontSize(C.fsSub)
            .fontColor(C.muted)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(actionOf())
          .fontSize(C.fsSub)
          .fontWeight(600)
          .fontColor(danger ? Light.warnInk : C.paper)
          .maxLines(1)
      }
      .width('100%')
      .constraintSize({ minHeight: 64 })
      .padding({ left: 18, right: 18, top: 10, bottom: 10 })
      .backgroundColor(this.pressedRow === 'plain:' + title ? Light.pressed : 0x00000000)
      .onTouch((event: TouchEvent) => {
        this.trackRowPress('plain:' + title, event);
      })
      .accessibilityText(title + '，' + actionOf())
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .onClick(() => {
        this.releaseRowPress();
        onTap();
      })
    }
    .width('100%')
  }

  @Builder
  switchRow(title: string, subOf: () => string, isOnOf: () => boolean, topLine: boolean, onTap: () => void) {
    Column() {
      if (topLine) {
        Column() {
          Row()
            .width('100%')
            .height(1)
            .backgroundColor(OFFLINE_ROW_DIVIDER)
        }
        .width('100%')
        .padding({ left: 18, right: 18 })
      }

      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text(title)
            .fontSize(C.fsBody)
            .fontWeight(600)
            .fontColor(C.paper)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(subOf())
            .fontSize(C.fsSub)
            .fontColor(C.muted)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        SettingsSwitchPill({ isOn: isOnOf() })
      }
      .width('100%')
      .constraintSize({ minHeight: 64 })
      .padding({ left: 18, right: 18, top: 10, bottom: 10 })
      .backgroundColor(this.pressedRow === 'switch:' + title ? Light.pressed : 0x00000000)
      .onTouch((event: TouchEvent) => {
        this.trackRowPress('switch:' + title, event);
      })
      .accessibilityText(title + '，' + (isOnOf() ? '已开启' : '已关闭'))
      .accessibilityRole(AccessibilityRoleType.SWITCH)
      .accessibilityChecked(isOnOf())
      .onClick(() => {
        this.releaseRowPress();
        onTap();
      })
    }
    .width('100%')
  }

  @Builder
  filterChip(label: string, key: string) {
    Text(label + ' ' + this.filterCount(key).toString())
      .fontSize(C.fsSub)
      .fontWeight(this.filter === key ? 700 : 600)
      .fontColor(this.filter === key ? C.onFlame : C.muted)
      .height(48)
      .layoutWeight(1)
      .textAlign(TextAlign.Center)
      .backgroundColor(this.filter === key ? C.flame : Light.glass)
      .border({ width: 1, color: this.filter === key ? C.flame : Light.glassLineStrong })
      .borderRadius(C.pill)
      .maxLines(1)
      .accessibilityText(label + '，' + this.filterCount(key).toString() + ' 项' +
        (this.filter === key ? '，当前筛选' : ''))
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilitySelected(this.filter === key)
      .onClick(() => {
        this.filter = key;
      })
  }

  @Builder
  bulkAction(label: string, enabled: boolean, danger: boolean, onTap: () => void) {
    Text(label)
      .fontSize(C.fsSub)
      .fontWeight(600)
      .fontColor(!enabled ? C.faint : (danger ? Light.warnInk : C.paper))
      .constraintSize({ minHeight: 48 })
      .layoutWeight(1)
      .padding({ top: 12, bottom: 12 })
      .textAlign(TextAlign.Center)
      .backgroundColor(Light.glass)
      .border({ width: 1, color: Light.glassLineStrong })
      .borderRadius(C.pill)
      .opacity(enabled ? 1 : 0.42)
      .maxLines(1)
      .accessibilityText(label + (enabled ? '' : '，当前不可用'))
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .enabled(enabled)
      .onClick(() => {
        if (enabled) {
          onTap();
        }
      })
  }

  @Builder
  taskAction(label: string, a11y: string, primary: boolean, danger: boolean, onTap: () => void) {
    Text(label)
      .fontSize(C.fsSub)
      .fontWeight(700)
      .fontColor(primary ? C.onFlame : (danger ? Light.warnInk : C.paper))
      .constraintSize({ minHeight: 48 })
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      .textAlign(TextAlign.Center)
      .backgroundColor(primary ? C.flame : Light.glass)
      .border({ width: 1, color: primary ? C.flame : Light.glassLineStrong })
      .borderRadius(C.pill)
      .maxLines(1)
      .accessibilityText(a11y)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .onClick(() => {
        onTap();
      })
  }

  /** 下载任务卡：标题、实时状态/速度、进度条、暂停/继续/重试/播放/删除。 */
  @Builder
  taskRow(task: VideoDownload) {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        Column({ space: 4 }) {
          Text(this.taskTitle(task))
            .fontSize(C.fsBody)
            .fontWeight(600)
            .fontColor(C.paper)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .lineHeight(20)
          if (task.status !== 'running' && task.status !== 'paused') {
            Text(VideoDownloadService.statusLabel(task))
              .fontSize(C.fsSub)
              .fontColor(task.status === 'failed' ? Light.warnInk : C.muted)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .lineHeight(18)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (task.status === 'completed') {
          Row({ space: 8 }) {
            this.taskAction('播放', '播放离线视频：' + this.taskTitle(task), true, false, () => {
              this.openTask(task);
            })
            this.taskAction('删除', '删除离线视频：' + this.taskTitle(task), false, true, () => {
              this.confirmRemove(task);
            })
          }
          .alignItems(VerticalAlign.Center)
        } else {
          this.taskAction(this.actionLabel(task),
            this.actionLabel(task) + '离线视频：' + this.taskTitle(task),
            task.status === 'failed',
            task.status === 'queued',
            () => {
              this.onTaskAction(task);
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      DownloadProgressView({ task: task })
    }
    .width('100%')
    .padding(16)
    .backgroundColor(Light.glass)
    .border({ width: 1, color: Light.glassLine })
    .borderRadius(C.radiusL)
    .margin({ bottom: 10 })
  }
}

/** routerMap 入口 */
@Builder
export function OfflineVideoBuilder(name: string, param: Object) {
  OfflineVideoPage()
}
