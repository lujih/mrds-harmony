import { VideoController } from '../controller/VideoController';
import { PlayConstants } from '../common/constants/PlayConstants';
import { PlayerModel } from '../common/model/PlayerModel';
import { VideoItem } from '../viewmodel/VideoItem';

/**
 * XComponentController 回调解耦：
 * 未设置 libraryname 的 SURFACE 组件由 onSurfaceCreated(surfaceId) 交付 surface，
 * 不能依赖仅在有 Native 库时触发的 onLoad（HarmonyOS API 26 XComponent 文档）。
 */
class MrdsPlayerSurfaceController extends XComponentController {
  surfaceCreated: (surfaceId: string) => void = (surfaceId: string): void => {
  };
  surfaceDestroyed: (surfaceId: string) => void = (surfaceId: string): void => {
  };

  onSurfaceCreated(surfaceId: string): void {
    this.surfaceCreated(surfaceId);
  }

  onSurfaceDestroyed(surfaceId: string): void {
    this.surfaceDestroyed(surfaceId);
  }
}

@ComponentV2
export struct PlayPlayer {
  @Consumer() playVideoModel: VideoController = new VideoController();
  @Consumer() videoList: VideoItem[] = []
  @Consumer() playerModel?: PlayerModel;
  @Consumer() xComponentWidth: number = 0
  @Consumer() xComponentHeight: number = 0
  @Consumer() videoWidth: number = 0
  @Consumer() videoHeight: number = 0
  @Consumer() isLandscape: boolean = false;
  @Local aspect: number = 9 / 16;
  private xComponentController: MrdsPlayerSurfaceController = new MrdsPlayerSurfaceController();
  private surfaceID: string = '';

  aboutToAppear(): void {
    this.xComponentController.surfaceCreated = (surfaceId: string): void => {
      this.surfaceID = surfaceId;
      if (this.videoList.length > 0) {
        this.playVideoModel.firstPlay(this.videoList, surfaceId);
      }
    };
    this.xComponentController.surfaceDestroyed = (surfaceId: string): void => {
      if (this.surfaceID === surfaceId) {
        this.surfaceID = '';
      }
      this.playVideoModel.onSurfaceDestroyed(surfaceId);
    };
  }

  /** 竖屏：surface 高度为宿主提供的可用媒体高度；横屏：填满可用高度。 */
  getComponentHeight(): string | number {
    if (this.isLandscape) {
      return '100%';
    }
    return this.xComponentHeight;
  }

  /**
   * 画面在父容器内等比 contain。外层 UIVideo 在竖屏为 calc(100% - 32vp)、横屏为宽度减 32，
   * 因此这里也必须扣除左右各 16vp 的可用区留白，不能使用整窗宽度。
   */
  private playerWidth(): number {
    const w: number = Math.max(0, this.xComponentWidth - 32);
    const h: number = this.xComponentHeight;
    const r: number = (this.videoWidth > 0 && this.videoHeight > 0) ?
      this.videoWidth / this.videoHeight : 16 / 9;
    if (w <= 0 || h <= 0) {
      return 0;
    }
    return Math.min(w, h * r);
  }

  private playerHeight(): number {
    const w: number = Math.max(0, this.xComponentWidth - 32);
    const h: number = this.xComponentHeight;
    const r: number = (this.videoWidth > 0 && this.videoHeight > 0) ?
      this.videoWidth / this.videoHeight : 16 / 9;
    if (w <= 0 || h <= 0) {
      return 0;
    }
    return Math.min(h, w / r);
  }

  build() {
    Row() {
      XComponent({
        id: PlayConstants.PLAYER_ID,
        type: XComponentType.SURFACE,
        controller: this.xComponentController,
      })
        .width(this.playerWidth())
        .height(this.playerHeight())
    }
    .alignItems(VerticalAlign.Center)
    .justifyContent(FlexAlign.Center)
  }
}
