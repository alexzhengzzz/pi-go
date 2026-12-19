import { UIContext } from '@kit.ArkUI';

// Register per window. Some phone builds resolve the generic serif family only for Latin text.
export function registerReadingFont(ui: UIContext): void {
  try {
    ui.getFont().registerFont({
      familyName: $r('app.string.reading_font'),
      familySrc: 'file:///system/fonts/NotoSerifCJK-Regular.ttc'
    });
  } catch {
    // ArkUI retains the system fallback on devices without the CJK serif collection.
  }
}
