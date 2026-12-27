let wearRectStorage = new LocalStorage();

@Entry(wearRectStorage)
@Component
struct WearableRectCard {
  @LocalStorageProp('dim') dim: string = '2*2';
  @LocalStorageProp('t0') t0: string = '';
  @LocalStorageProp('t1') t1: string = '';
  @LocalStorageProp('t2') t2: string = '';
  @LocalStorageProp('t3') t3: string = '';
  @LocalStorageProp('t4') t4: string = '';
  @LocalStorageProp('t5') t5: string = '';
  @LocalStorageProp('t6') t6: string = '';
  @LocalStorageProp('t7') t7: string = '';
  @LocalStorageProp('t8') t8: string = '';
  @LocalStorageProp('p0') p0: string = '';
  @LocalStorageProp('p1') p1: string = '';
  @LocalStorageProp('p2') p2: string = '';
  @LocalStorageProp('p3') p3: string = '';
  @LocalStorageProp('p4') p4: string = '';
  @LocalStorageProp('p5') p5: string = '';
  @LocalStorageProp('p6') p6: string = '';
  @LocalStorageProp('p7') p7: string = '';
  @LocalStorageProp('p8') p8: string = '';

  /** 只展示未完成项，去掉头部统计；按真实卡片高度尽量多排几条，避免底部裁切/留空。 */
  private maxItems(): number {
    if (this.dim === '3*3') {
      return 8;
    }
    if (this.dim === '2*3') {
      return 5;
    }
    return 4;
  }

  private priorityColor(priority: string): ResourceColor {
    if (priority === '0') {
      return '#E5484D';
    }
    if (priority === '1') {
      return '#F58A00';
    }
    return $r('app.color.card_text_secondary');
  }

  @Builder
  private ItemRow(title: string, priority: string) {
    if (title.length > 0) {
      Row({ space: 5 }) {
        Circle({ width: 5, height: 5 })
          .fill(this.priorityColor(priority))
        Text(title)
          .fontSize(12)
          .fontColor($r('app.color.card_text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .textAlign(TextAlign.Start)
      }
      .width('100%')
      .height(20)
      .justifyContent(FlexAlign.Start)
    }
  }

  build() {
    Column({ space: 1 }) {
      if (this.t0.length === 0) {
        Text('暂无待办')
          .fontSize(12)
          .fontColor($r('app.color.card_text_secondary'))
      } else {
        this.ItemRow(this.t0, this.p0)
        this.ItemRow(this.t1, this.p1)
        this.ItemRow(this.t2, this.p2)
        this.ItemRow(this.t3, this.p3)
        if (this.maxItems() >= 5) {
          this.ItemRow(this.t4, this.p4)
        }
        if (this.maxItems() >= 8) {
          this.ItemRow(this.t5, this.p5)
          this.ItemRow(this.t6, this.p6)
          this.ItemRow(this.t7, this.p7)
        }
      }
    }
    .width('100%')
    .height('100%')
    .justifyContent(this.t0.length === 0 ? FlexAlign.Center : FlexAlign.Start)
    .alignItems(this.t0.length === 0 ? HorizontalAlign.Center : HorizontalAlign.Start)
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .backgroundColor($r('app.color.card_bg'))
    .onClick(() => {
      postCardAction(this, {
        action: 'router',
        bundleName: 'top.askhow.quicktodo',
        moduleName: 'wearable',
        abilityName: 'WearableAbility'
      });
    })
  }
}

export {};
