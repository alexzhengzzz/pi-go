import { curves } from '@kit.ArkUI';

function pushCurve(): ICurve {
  return curves.cubicBezierCurve(0.2, 0.9, 0.2, 1.0);
}

function popCurve(): ICurve {
  return curves.cubicBezierCurve(0.22, 0.92, 0.24, 1.0);
}

function dismissCurve(): ICurve {
  return curves.cubicBezierCurve(0.28, 0.78, 0.16, 1.0);
}

export function pageParallaxAnimation(entering: boolean): AnimateParam {
  return {
    duration: entering ? 300 : 260,
    curve: entering ? pushCurve() : popCurve()
  };
}

export function pageEdgeShadow(darkMode: boolean): ShadowOptions {
  return {
    radius: 28,
    color: darkMode ? '#66000000' : '#24000000',
    offsetX: -6,
    offsetY: 0
  };
}

export function sheetTopShadow(darkMode: boolean): ShadowOptions {
  return {
    radius: 24,
    color: darkMode ? '#5C000000' : '#20000000',
    offsetX: 0,
    offsetY: -6
  };
}

export function pagePushTransition(motionEnabled: boolean = true): TransitionEffect {
  if (!motionEnabled) {
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: 140, curve: Curve.EaseOut }),
      TransitionEffect.OPACITY.animation({ duration: 120, curve: Curve.EaseIn })
    );
  }
  return TransitionEffect.asymmetric(
    TransitionEffect.move(TransitionEdge.END)
      .animation({ duration: 300, curve: pushCurve() }),
    TransitionEffect.move(TransitionEdge.END)
      .animation({ duration: 260, curve: popCurve() })
  );
}

export function sheetSlideTransition(motionEnabled: boolean = true): TransitionEffect {
  if (!motionEnabled) {
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: 140, curve: Curve.EaseOut }),
      TransitionEffect.OPACITY.animation({ duration: 120, curve: Curve.EaseIn })
    );
  }
  return TransitionEffect.asymmetric(
    TransitionEffect.move(TransitionEdge.BOTTOM)
      .animation({ duration: 300, curve: pushCurve() }),
    TransitionEffect.move(TransitionEdge.BOTTOM)
      .animation({ duration: 240, curve: dismissCurve() })
  );
}

export function subPageTransition(motionEnabled: boolean = true): TransitionEffect {
  if (!motionEnabled) {
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: 130, curve: Curve.EaseOut }),
      TransitionEffect.OPACITY.animation({ duration: 110, curve: Curve.EaseIn })
    );
  }
  return TransitionEffect.asymmetric(
    TransitionEffect.OPACITY.combine(TransitionEffect.translate({ x: 36 }))
      .animation({ duration: 260, curve: pushCurve() }),
    TransitionEffect.OPACITY.combine(TransitionEffect.translate({ x: 36 }))
      .animation({ duration: 200, curve: popCurve() })
  );
}

export function parentPageTransition(motionEnabled: boolean = true): TransitionEffect {
  if (!motionEnabled) {
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: 130, curve: Curve.EaseOut }),
      TransitionEffect.OPACITY.animation({ duration: 110, curve: Curve.EaseIn })
    );
  }
  return TransitionEffect.asymmetric(
    TransitionEffect.OPACITY.combine(TransitionEffect.translate({ x: -24 }))
      .animation({ duration: 240, curve: popCurve() }),
    TransitionEffect.OPACITY.combine(TransitionEffect.translate({ x: -24 }))
      .animation({ duration: 180, curve: dismissCurve() })
  );
}

export function drawerSlideTransition(motionEnabled: boolean = true): TransitionEffect {
  if (!motionEnabled) {
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: 140, curve: Curve.EaseOut }),
      TransitionEffect.OPACITY.animation({ duration: 120, curve: Curve.EaseIn })
    );
  }
  return TransitionEffect.asymmetric(
    TransitionEffect.move(TransitionEdge.START)
      .animation({ duration: 280, curve: pushCurve() }),
    TransitionEffect.move(TransitionEdge.START)
      .animation({ duration: 220, curve: dismissCurve() })
  );
}

export function modalFadeTransition(): TransitionEffect {
  return TransitionEffect.asymmetric(
    TransitionEffect.OPACITY.animation({ duration: 200, curve: Curve.EaseOut }),
    TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseIn })
  );
}

export function modalCardTransition(): TransitionEffect {
  return TransitionEffect.asymmetric(
    TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
      .animation({ duration: 240, curve: pushCurve() }),
    TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }))
      .animation({ duration: 180, curve: dismissCurve() })
  );
}

export function bannerTransition(): TransitionEffect {
  return TransitionEffect.asymmetric(
    TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -12 }))
      .animation({ duration: 220, curve: pushCurve() }),
    TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -8 }))
      .animation({ duration: 160, curve: dismissCurve() })
  );
}
