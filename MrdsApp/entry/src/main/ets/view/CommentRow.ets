import { C } from '../common/Theme';
import { CommentItem } from '../model/Models';

/** 单条评论（含楼中楼），供 LazyForEach 复用 */
@Reusable
@Component
export struct CommentRow {
  @Prop comment: CommentItem = { id: '', author: '', text: '', date: '', children: [] };

  aboutToReuse(params: Record<string, Object>): void {
    const next: CommentItem | undefined = params.comment as CommentItem;
    if (next !== undefined) {
      this.comment = next;
    }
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
          ForEach(this.comment.children, (child: CommentItem) => {
            Column({ space: 2 }) {
              Text(child.author + ' · ' + child.date)
                .fontSize(C.fsMicro)
                .fontColor(C.muted)
              Text(child.text)
                .fontSize(C.fsMicro)
                .fontColor(C.paper)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
          }, (child: CommentItem) => child.id)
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
