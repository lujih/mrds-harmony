import { C, Light } from '../common/Theme';
import { VideoDownload, VideoDownloadService } from '../service/VideoDownloadService';

/**
 * 下载实时进度子组件（状态管理 V2 首批迁移）：
 * - 任务模型 VideoDownload 为 @ObservedV2，进度/状态/速度/大小为 @Trace；
 * - 本组件用 @ComponentV2 + @Param 直接观察任务对象，不依赖父级 V1 行键重建；
 * - 行为由 VideoDownloadService 驱动，UI 不持有副本。
 */
@ComponentV2
export struct DownloadProgressView {
  @Require @Param task: VideoDownload;

  build() {
    if (this.task.status === 'running' || this.task.status === 'paused') {
      Column({ space: 6 }) {
        Text(VideoDownloadService.statusLabel(this.task))
          .fontSize(C.fsSub)
          .fontColor(C.muted)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .lineHeight(18)
          .width('100%')
        Progress({
          value: Math.round(Math.max(0, Math.min(1, this.task.progress)) * 100),
          total: 100,
          type: ProgressType.Linear
        })
          .width('100%')
          .height(6)
          .color(this.task.status === 'paused' ? C.muted : C.flame)
          .backgroundColor(Light.hairline)
          .borderRadius(C.pill)
          .accessibilityRole(AccessibilityRoleType.PROGRESS)
          .accessibilityText('下载进度 ' + Math.round(this.task.progress * 100).toString() + '%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }
}
