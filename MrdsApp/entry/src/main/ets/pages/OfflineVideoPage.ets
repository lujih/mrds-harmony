import { HdsNavDestination } from '@kit.UIDesignKit';
import { AmbientGlow, GlassPanel, RoundBackButton } from '../view/LightChrome';
import { SettingsSwitchPill } from '../view/SettingsSwitchPill';
import { C, Light, T } from '../common/Theme';
import { VideoDownload, VideoDownloadService } from '../service/VideoDownloadService';
import { SiteService } from '../service/SiteService';
import { Nav } from '../service/Nav';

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

  aboutToAppear(): void {
    this.downloadRev = AppStorage.get<number>('downloadRev') ?? 0;
  }

  private topInset(): number {
    return this.getUIContext().px2vp(this.topAvoid);
  }

  /** 读取响应式 revision，确保服务发布进度后摘要与列表跟着刷新。 */
  private downloadItems(): VideoDownload[] {
    return this.downloadRev < 0 ? [] : VideoDownloadService.list();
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
      VideoDownloadService.remove(task.itemId, task.videoIndex);
      this.toast('已删除离线视频', 1600);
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
              this.groupLabel('离线视频', this.summary(), true)
              Column() {
                GlassPanel({ radius: 24 }) {
                  Column() {
                    if (!this.videoDownloadSupported) {
                      this.notice('当前系统低于 HarmonyOS 7，视频离线下载不可用。')
                    } else {
                      this.switchRow('仅 Wi-Fi 下载',
                        () => this.downloadWifiOnly ? '默认开启 · 蜂窝网络下不消耗流量' : '已关闭 · 允许使用蜂窝流量继续下载',
                        () => this.downloadWifiOnly,
                        false,
                        () => {
                          VideoDownloadService.setWifiOnly(!this.downloadWifiOnly);
                          this.toast(this.downloadWifiOnly ? '已开启仅 Wi-Fi 下载' : '已允许蜂窝网络下载', 1600);
                        })
                      if (this.downloadItems().length === 0) {
                        this.notice('还没有离线视频。在详情页点“缓存到本机”，下载完成后可离线播放。')
                      } else {
                        ForEach(this.downloadItems(), (task: VideoDownload) => {
                          this.taskRow(task)
                        }, (task: VideoDownload) => task.itemId + '#' + task.videoIndex.toString() + ':' +
                          task.updatedAt.toString() + ':' + task.status)
                        if (VideoDownloadService.count() > 0) {
                          this.plainRow('清除已完成的离线视频',
                            () => '释放本地存储 · 不影响图文缓存',
                            () => '清除',
                            true,
                            true,
                            () => {
                              const n: number = VideoDownloadService.clearCompleted();
                              this.toast('已清除 ' + n.toString() + ' 个离线视频', 1600);
                            })
                        }
                      }
                    }
                  }
                  .width('100%')
                }
              }
              .width('100%')
              .padding({ left: C.pageH, right: C.pageH })

              Text('离线视频只保存在应用内，卸载应用或清除数据会一并删除；下载与播放不会把文件导出到公共目录。')
                .fontSize(C.fsSub)
                .lineHeight(19)
                .fontColor(C.faint)
                .maxFontScale(1.2)
                .width('100%')
                .padding({ left: C.pageH, right: C.pageH, top: 16 })
            }
            .width('100%')
            .padding({ top: 2, bottom: 32 })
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

      Text(this.downloadItems().length.toString() + ' 项')
        .fontSize(C.fsSub)
        .fontWeight(700)
        .fontFeature('"tnum" 1')
        .fontColor(C.muted)
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .backgroundColor(Light.glass)
        .border({ width: 1, color: Light.glassLine })
        .borderRadius(C.pill)
        .maxLines(1)
        .accessibilityText('离线视频 ' + this.downloadItems().length.toString() + ' 项')
    }
    .width('100%')
    .height(60 + this.topInset())
    .padding({ left: 16, right: C.pageH, top: this.topInset() })
    .backgroundColor(Light.glassStrong)
    .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
    .border({ width: { bottom: 1 }, color: { bottom: Light.glassLine } })
  }

  // ======================= 分组与行 =======================

  @Builder
  groupLabel(label: string, desc: string, first: boolean) {
    Column({ space: 3 }) {
      Text(label)
        .fontSize(C.fsLead)
        .fontWeight(700)
        .fontColor(C.paper)
        .maxLines(1)
        .maxFontScale(1.2)
      Text(desc)
        .fontSize(C.fsSub)
        .fontColor(C.muted)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .maxFontScale(1.2)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: C.pageH, right: C.pageH, top: first ? 14 : 28, bottom: 10 })
  }

  @Builder
  notice(text: string) {
    Row() {
      Text(text)
        .fontSize(C.fsSub)
        .fontColor(C.muted)
        .maxLines(3)
        .maxFontScale(1.2)
        .lineHeight(19)
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 14, bottom: 16 })
  }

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
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .maxFontScale(1.2)
          Text(subOf())
            .fontSize(C.fsSub)
            .fontColor(C.muted)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .maxFontScale(1.2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(actionOf())
          .fontSize(C.fsSub)
          .fontWeight(600)
          .fontColor(danger ? Light.warnInk : C.paper)
          .maxLines(1)
          .maxFontScale(1.2)
      }
      .width('100%')
      .height(60)
      .padding({ left: 18, right: 18 })
      .backgroundColor(this.pressedRow === 'plain:' + title ? Light.pressed : 0x00000000)
      .onTouch((event: TouchEvent) => {
        this.trackRowPress('plain:' + title, event);
      })
      .accessibilityText(title + '，' + actionOf())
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
            .maxLines(1)
            .maxFontScale(1.2)
          Text(subOf())
            .fontSize(C.fsSub)
            .fontColor(C.muted)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .maxFontScale(1.2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        SettingsSwitchPill({ isOn: isOnOf() })
      }
      .width('100%')
      .height(60)
      .padding({ left: 18, right: 18 })
      .backgroundColor(this.pressedRow === 'switch:' + title ? Light.pressed : 0x00000000)
      .onTouch((event: TouchEvent) => {
        this.trackRowPress('switch:' + title, event);
      })
      .accessibilityText(title + '，' + (isOnOf() ? '已开启' : '已关闭'))
      .onClick(() => {
        this.releaseRowPress();
        onTap();
      })
    }
    .width('100%')
  }

  /** 下载任务行：标题、实时状态/速度、进度条、暂停/继续/重试/删除。 */
  @Builder
  taskRow(task: VideoDownload) {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        Column({ space: 4 }) {
          Text(this.taskTitle(task))
            .fontSize(C.fsBody)
            .fontWeight(600)
            .fontColor(C.paperSoft)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .maxFontScale(1.2)
          Text(VideoDownloadService.statusLabel(task))
            .fontSize(C.fsSub)
            .fontColor(task.status === 'failed' ? Light.warnInk : C.muted)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .maxFontScale(1.2)
            .lineHeight(18)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(this.actionLabel(task))
          .fontSize(C.fsSub)
          .fontWeight(600)
          .fontColor(task.status === 'completed' ? Light.warnInk : C.paper)
          .maxFontScale(1.2)
          .padding({ left: 8, top: 14, bottom: 14 })
          .accessibilityText(this.actionLabel(task) + '离线视频：' +
            this.taskTitle(task))
          .onClick(() => {
            this.onTaskAction(task);
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (task.status === 'running' || task.status === 'paused') {
        Progress({ value: Math.round(Math.max(0, Math.min(1, task.progress)) * 100), total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(4)
          .color(task.status === 'paused' ? C.muted : C.flame)
          .backgroundColor(Light.hairline)
          .borderRadius(C.pill)
      }
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 12, bottom: 14 })
    .border({ width: { top: 1 }, color: { top: OFFLINE_ROW_DIVIDER } })
  }
}

/** routerMap 入口 */
@Builder
export function OfflineVideoBuilder(name: string, param: Object) {
  OfflineVideoPage()
}
