import { C, T } from '../common/Theme';
import { CommentItem } from '../model/Models';
import { CommentList } from './CommentList';

/**
 * 详情页评论区（与详情页同一套表面语言）
 *
 * 排版理由：
 * - 分节头与「继续阅读」同构：主标 15/800 + 副标「COMMENTS · N 条」9/700 C.faint，
 *   两节读起来是同一条视觉序列，不是各自为政的标题。
 * - 列表放进 C.surface + C.line + 16 圆角的卡片里，和视频画框、图集缩略图形成
 *   「面 / 描边 / 圆角」一致的三件套；空态给一句 C.faint 提示，不留白块。
 * - 输入区整体胶囊：C.raised 底 + 1vp C.line 描边 + 16 内缩；发送键是页面里
 *   唯一另一处 C.flame 实心（与收藏主按钮同源，不引入新色）。
 * - 不改 CommentRow/CommentList（不在本次授权文件内），只在外层收敛表面。
 */
@Component
export struct DetailComments {
  @Prop comments: CommentItem[] = [];
  onSend: (text: string) => Promise<boolean> = async () => false;
  @State text: string = '';
  @State submitting: boolean = false;

  private async submit(): Promise<void> {
    if (this.submitting) {
      return;
    }
    const body: string = this.text.trim();
    if (body.length === 0) {
      return;
    }
    const draftAtSubmit: string = this.text;
    this.submitting = true;
    let ok: boolean = false;
    try {
      ok = await this.onSend(body);
    } catch (e) {
      ok = false;
    } finally {
      this.submitting = false;
    }
    // 只有提交成功且输入框仍是提交时的草稿才清空；失败或被用户改写都保留草稿。
    if (ok && this.text === draftAtSubmit) {
      this.text = '';
    }
  }

  build() {
    Column() {
      // 分节头
      Column() {
        Text('评论')
          .fontSize(15)
          .fontWeight(800)
          .fontColor(C.paper)
          .maxFontScale(1.2)
        Text('COMMENTS · ' + this.comments.length.toString() + ' 条')
          .fontSize(C.fsMicro)
          .fontWeight(700)
          .letterSpacing(T.trackKicker)
          .fontColor(C.faint)
          .margin({ top: 3 })
          .maxFontScale(1.2)
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding({ top: 16, bottom: 10 })

      // 列表卡片
      Column() {
        if (this.comments.length === 0) {
          Text('还没有评论，来说两句')
            .fontSize(11.5)
            .fontColor(C.faint)
            .maxFontScale(1.2)
        } else {
          CommentList({
            comments: this.comments,
            listHeight: Math.min(520, this.comments.length * 80)
          })
        }
      }
      .width('100%')
      .padding({
        left: 14,
        right: 14,
        top: this.comments.length === 0 ? 18 : 12,
        bottom: this.comments.length === 0 ? 18 : 12
      })
      .backgroundColor(C.surface)
      .borderRadius(C.radiusL)
      .border({ width: 1, color: C.line })
      .alignItems(HorizontalAlign.Start)

      // 输入区：胶囊
      Row({ space: 8 }) {
        TextInput({ text: this.text, placeholder: '说点什么…' })
          .layoutWeight(1)
          .height(42)
          .borderRadius(C.pill)
          .backgroundColor(C.raised)
          .border({ width: 1, color: C.line })
          .padding({ left: 16, right: 16 })
          .fontSize(13)
          .fontColor(C.paper)
          .placeholderColor(C.faint)
          .caretColor(C.flame)
          .onChange((value: string) => {
            this.text = value;
          })
          .onSubmit(() => {
            this.submit().catch(() => {
            });
          })

        Text(this.submitting ? '发送中' : '发送')
          .fontSize(13)
          .fontWeight(800)
          .fontColor(C.onFlame)
          .height(42)
          .padding({ left: 18, right: 18 })
          .borderRadius(C.pill)
          .backgroundColor(C.flame)
          .textAlign(TextAlign.Center)
          .maxFontScale(1.2)
          .opacity(this.submitting ? 0.6 : 1)
          .onClick(() => {
            this.submit().catch(() => {
            });
          })
      }
      .width('100%')
      .margin({ top: 12 })
    }
    .width('100%')
  }
}
