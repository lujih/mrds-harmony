import { C } from '../common/Theme';
import { CommentItem } from '../model/Models';

/** 楼中楼首屏只渲染少量回复，其余按需展开，避免单条评论上千回复阻塞主线程 */
const CHILD_FIRST: number = 3;
const CHILD_STEP: number = 20;

/** 单条评论（含楼中楼），供 LazyForEach 复用 */
@Reusable
@Component
export struct CommentRow {
  @Prop comment: CommentItem = { id: '', author: '', text: '', date: '', children: [] };
  @State shownChildren: number = CHILD_FIRST;

  aboutToReuse(params: Record<string, Object>): void {
    const next: CommentItem | undefined = params.comment as CommentItem;
    if (next !== undefined) {
      this.comment = next;
      this.shownChildren = CHILD_FIRST;
    }
  }

  private visibleChildren(): CommentItem[] {
    return this.comment.children.slice(0, this.shownChildren);
  }

  private childTotal(): number {
    return this.comment.childTotal ?? this.comment.children.length;
  }

  build() {
    Column({ space: 3 }) {
      Row({ space: 8 }) {
        Text(this.comment.author)
          .fontSize(C.fsMicro)
          .fontColor(C.muted)
        Text(this.comment.date)
          .fontSize(C.fsMicro)
          .fontColor(C.dim)
      }
      Text(this.comment.text)
        .fontSize(C.fsSub)
        .fontColor(C.paper)
        .width('100%')
      if (this.comment.children.length > 0) {
        Column({ space: 4 }) {
          ForEach(this.visibleChildren(), (child: CommentItem) => {
            Column({ space: 2 }) {
              Text(child.author + ' · ' + child.date)
                .fontSize(C.fsMicro)
                .fontColor(C.muted)
              Text(child.text)
                .fontSize(C.fsSub)
                .fontColor(C.paper)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
          }, (child: CommentItem) => child.id)
          if (this.comment.children.length > this.shownChildren) {
            Text('展开其余 ' + (this.comment.children.length - this.shownChildren).toString() + ' 条回复')
              .fontSize(C.fsSub)
              .fontColor(C.paperSoft)
              .width('100%')
              .constraintSize({ minHeight: 48 })
              .padding({ top: 12, bottom: 12 })
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityText('展开其余 ' + (this.comment.children.length - this.shownChildren).toString() + ' 条回复')
              .onClick(() => {
                this.shownChildren = Math.min(this.comment.children.length, this.shownChildren + CHILD_STEP);
              })
          } else if (this.childTotal() > this.comment.children.length) {
            Text('共 ' + this.childTotal().toString() + ' 条回复，仅显示前 ' +
              this.comment.children.length.toString() + ' 条')
              .fontSize(C.fsMicro)
              .fontColor(C.muted)
              .padding({ top: 6, bottom: 6 })
          }
        }
        .width('100%')
        .padding({ left: 10 })
        .border({ width: { left: 2 }, color: { left: C.rule } })
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }
}
