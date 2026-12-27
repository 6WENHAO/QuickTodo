let wearCircleStorage = new LocalStorage();

@Entry(wearCircleStorage)
@Component
struct WearableCircleCard {
  @LocalStorageProp('t0') t0: string = '';
  @LocalStorageProp('t1') t1: string = '';
  @LocalStorageProp('t2') t2: string = '';
  @LocalStorageProp('t3') t3: string = '';
  @LocalStorageProp('t4') t4: string = '';
  @LocalStorageProp('p0') p0: string = '';
  @LocalStorageProp('p1') p1: string = '';
  @LocalStorageProp('p2') p2: string = '';
  @LocalStorageProp('p3') p3: string = '';
  @LocalStorageProp('p4') p4: string = '';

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
      Row({ space: 4 }) {
        Circle({ width: 4, height: 4 })
          .fill(this.priorityColor(priority))
        Text(title)
          .fontSize(11)
          .fontColor($r('app.color.card_text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .width('100%')
      .height(19)
      .justifyContent(FlexAlign.Start)
      .alignItems(VerticalAlign.Center)
    }
  }

  build() {
    Column({ space: 1 }) {
      if (this.t0.length === 0) {
        Text('暂无待办')
          .fontSize(11)
          .fontColor($r('app.color.card_text_secondary'))
      } else {
        this.ItemRow(this.t0, this.p0)
        this.ItemRow(this.t1, this.p1)
        this.ItemRow(this.t2, this.p2)
        this.ItemRow(this.t3, this.p3)
        this.ItemRow(this.t4, this.p4)
      }
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 30, right: 30 })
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
