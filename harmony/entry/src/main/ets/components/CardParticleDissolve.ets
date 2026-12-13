const PARTICLE_DISSOLVE_MS = 440;

@ComponentV2
export struct CardParticleDissolve {
  @Param accentColor: string = '#2563EB';
  @Param darkMode: boolean = false;
  @Param motionEnabled: boolean = true;
  @Param onFinished: () => void = () => {};

  @Local private fieldW: number = 340;
  @Local private fieldH: number = 110;
  @Local private sweepStarted: boolean = false;
  private finishTimer: number = -1;

  aboutToAppear(): void {
    this.finishTimer = setTimeout(() => {
      this.finishTimer = -1;
      this.onFinished();
    }, this.motionEnabled ? PARTICLE_DISSOLVE_MS : 140);
  }

  aboutToDisappear(): void {
    if (this.finishTimer !== -1) {
      clearTimeout(this.finishTimer);
      this.finishTimer = -1;
    }
  }

  build() {
    Stack() {
      if (this.motionEnabled) {
      // 柔光消散扫光带：自右向左轻扫，与卡片雾化同步
      Row()
        .width('36%')
        .height('100%')
        .borderRadius(16)
        .linearGradient({
          direction: GradientDirection.Left,
          colors: [
            ['#00FFFFFF', 0.0],
            [this.darkMode ? '#28FFFFFF' : '#30FFFFFF', 0.45],
            ['#00FFFFFF', 1.0]
          ]
        })
        .translate({ x: this.sweepStarted ? -this.fieldW * 0.72 : this.fieldW * 0.42 })
        .opacity(this.sweepStarted ? 0 : 0.9)
        .animation({ duration: 240, curve: Curve.Friction })

      // 鸿蒙原生 GPU 粒子系统（三层微粒 + 原生速度场 / 涟漪场 / 噪声扰动场）
      Particle({
        particles: [
          // 第一层：超细微尘（0.95vp），营造轻盈细腻的沙化感
          {
            emitter: {
              particle: {
                type: ParticleType.POINT,
                config: {
                  radius: 0.95
                },
                count: 240,
                lifetime: 360,
                lifetimeRange: 130
              },
              emitRate: 2800,
              shape: ParticleEmitterShape.RECTANGLE,
              position: ['0%', '0%'],
              size: ['100%', '100%']
            },
            color: {
              range: this.darkMode ? ['#F1F5F9', '#94A3B8'] : ['#94A3B8', '#CBD5E1'],
              distributionType: DistributionType.UNIFORM
            },
            opacity: {
              range: [0.0, 0.72],
              updater: {
                type: ParticleUpdater.CURVE,
                config: [
                  { from: 0.0, to: 0.72, startMillis: 0, endMillis: 50, curve: Curve.EaseOut },
                  { from: 0.72, to: 0.0, startMillis: 50, endMillis: 360, curve: Curve.EaseIn }
                ]
              }
            },
            scale: {
              range: [0.65, 1.15],
              updater: {
                type: ParticleUpdater.CURVE,
                config: [
                  { from: 1.0, to: 0.15, startMillis: 0, endMillis: 360, curve: Curve.EaseOut }
                ]
              }
            },
            velocity: {
              speed: [18, 56],
              angle: [185, 295]
            },
            acceleration: {
              speed: {
                range: [8, 22]
              },
              angle: {
                range: [220, 275]
              }
            }
          },
          // 第二层：中粒柔雾（1.45vp），增加消散层次感
          {
            emitter: {
              particle: {
                type: ParticleType.POINT,
                config: {
                  radius: 1.45
                },
                count: 90,
                lifetime: 400,
                lifetimeRange: 110
              },
              emitRate: 1500,
              shape: ParticleEmitterShape.RECTANGLE,
              position: ['4%', '4%'],
              size: ['92%', '92%']
            },
            color: {
              range: this.darkMode ? ['#CBD5E1', '#64748B'] : ['#64748B', '#94A3B8'],
              distributionType: DistributionType.UNIFORM
            },
            opacity: {
              range: [0.0, 0.62],
              updater: {
                type: ParticleUpdater.CURVE,
                config: [
                  { from: 0.0, to: 0.62, startMillis: 0, endMillis: 60, curve: Curve.EaseOut },
                  { from: 0.62, to: 0.0, startMillis: 60, endMillis: 400, curve: Curve.EaseIn }
                ]
              }
            },
            scale: {
              range: [0.55, 1.1],
              updater: {
                type: ParticleUpdater.CURVE,
                config: [
                  { from: 0.95, to: 0.1, startMillis: 0, endMillis: 400, curve: Curve.EaseOut }
                ]
              }
            },
            velocity: {
              speed: [24, 68],
              angle: [190, 290]
            },
            acceleration: {
              speed: {
                range: [10, 26]
              },
              angle: {
                range: [225, 270]
              }
            }
          },
          // 第三层：主题色微光星尘（1.8vp），轻盈点缀收尾
          {
            emitter: {
              particle: {
                type: ParticleType.POINT,
                config: {
                  radius: 1.8
                },
                count: 36,
                lifetime: 430,
                lifetimeRange: 90
              },
              emitRate: 900,
              shape: ParticleEmitterShape.RECTANGLE,
              position: ['2%', '6%'],
              size: ['96%', '88%']
            },
            color: {
              range: [this.accentColor, this.darkMode ? '#F8FAFC' : this.accentColor],
              distributionType: DistributionType.UNIFORM
            },
            opacity: {
              range: [0.0, 0.88],
              updater: {
                type: ParticleUpdater.CURVE,
                config: [
                  { from: 0.0, to: 0.88, startMillis: 0, endMillis: 65, curve: Curve.EaseOut },
                  { from: 0.88, to: 0.0, startMillis: 65, endMillis: 430, curve: Curve.EaseIn }
                ]
              }
            },
            scale: {
              range: [0.45, 1.0],
              updater: {
                type: ParticleUpdater.CURVE,
                config: [
                  { from: 0.5, to: 1.1, startMillis: 0, endMillis: 85, curve: Curve.EaseOut },
                  { from: 1.1, to: 0.08, startMillis: 85, endMillis: 430, curve: Curve.EaseIn }
                ]
              }
            },
            velocity: {
              speed: [30, 82],
              angle: [195, 285]
            },
            acceleration: {
              speed: {
                range: [12, 30]
              },
              angle: {
                range: [230, 270]
              }
            }
          }
        ]
      })
        .width('100%')
        .height('100%')
        .clip(false)
        .velocityFields([
          {
            velocity: { x: -42, y: -26 },
            region: {
              shape: DisturbanceFieldShape.RECT,
              position: { x: this.fieldW * 0.5, y: this.fieldH * 0.5 },
              size: { width: this.fieldW * 1.4, height: this.fieldH * 1.6 }
            }
          }
        ])
        .rippleFields([
          {
            amplitude: 26,
            wavelength: 96,
            waveSpeed: 220,
            attenuation: 0.35,
            center: { x: this.fieldW * 0.82, y: this.fieldH * 0.5 },
            region: {
              shape: DisturbanceFieldShape.RECT,
              position: { x: this.fieldW * 0.5, y: this.fieldH * 0.5 },
              size: { width: this.fieldW * 1.3, height: this.fieldH * 1.5 }
            }
          }
        ])
        .disturbanceFields([
          {
            strength: 8,
            shape: DisturbanceFieldShape.ELLIPSE,
            size: { width: this.fieldW, height: this.fieldH },
            position: { x: this.fieldW * 0.5, y: this.fieldH * 0.5 },
            feather: 36,
            noiseScale: 18,
            noiseFrequency: 20,
            noiseAmplitude: 7
          }
        ])
      }
    }
    .width('100%')
    .height('100%')
    .clip(false)
    .hitTestBehavior(HitTestMode.None)
    .onAppear(() => {
      this.sweepStarted = true;
    })
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w = Number(newArea.width);
      const h = Number(newArea.height);
      if (w > 0) this.fieldW = w;
      if (h > 0) this.fieldH = h;
    })
  }
}
