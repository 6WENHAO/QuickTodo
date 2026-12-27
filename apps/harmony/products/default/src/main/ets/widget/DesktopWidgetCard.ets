let desktopCardStorage = new LocalStorage();

@Entry(desktopCardStorage)
@Component
struct DesktopWidgetCard {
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
  @LocalStorageProp('t9') t9: string = '';
  @LocalStorageProp('t10') t10: string = '';
  @LocalStorageProp('t11') t11: string = '';
  @LocalStorageProp('p0') p0: string = '';
  @LocalStorageProp('p1') p1: string = '';
  @LocalStorageProp('p2') p2: string = '';
  @LocalStorageProp('p3') p3: string = '';
  @LocalStorageProp('p4') p4: string = '';
  @LocalStorageProp('p5') p5: string = '';
  @LocalStorageProp('p6') p6: string = '';
  @LocalStorageProp('p7') p7: string = '';
  @LocalStorageProp('p8') p8: string = '';
  @LocalStorageProp('p9') p9: string = '';
  @LocalStorageProp('p10') p10: string = '';
  @LocalStorageProp('p11') p11: string = '';

  /** 只展示未完成项，不显示统计/进度等头部信息，尽量多排几条。 */
  private maxItems(): number {
    if (this.dim === '1*2') {
      return 2;
    }
    if (this.dim === '4*4') {
      return 12;
    }
    return 6;
  }

  private rowHeight(): number {
    return this.dim === '1*2' ? 22 : 21;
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
      Row({ space: 6 }) {
        Circle({ width: 5, height: 5 })
          .fill(this.priorityColor(priority))
        Text(title)
          .fontSize(12)
          .fontColor($r('app.color.card_text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .width('100%')
      .height(this.rowHeight())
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
        if (this.maxItems() >= 4) {
          this.ItemRow(this.t2, this.p2)
          this.ItemRow(this.t3, this.p3)
        }
        if (this.maxItems() >= 6) {
          this.ItemRow(this.t4, this.p4)
          this.ItemRow(this.t5, this.p5)
        }
        if (this.maxItems() >= 12) {
          this.ItemRow(this.t6, this.p6)
          this.ItemRow(this.t7, this.p7)
          this.ItemRow(this.t8, this.p8)
          this.ItemRow(this.t9, this.p9)
          this.ItemRow(this.t10, this.p10)
          this.ItemRow(this.t11, this.p11)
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
        moduleName: 'entry',
        abilityName: 'EntryAbility'
      });
    })
  }
}

export {};
