import { MainShell } from 'todo_feature';

@Entry
@Component
struct Index {
  build() {
    Column() {
      MainShell()
        .width('100%')
        .height('100%')
    }
    .width('100%')
    .height('100%')
  }
}
