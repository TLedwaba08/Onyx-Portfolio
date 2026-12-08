//
//  CharacterSVG.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI

// MARK: - Character Canvas
/// Pure drawing view — no state, no animation logic.
/// Receives mouthOpenAmount (0 = closed flat line, 1 = fully open arc)
/// and renders the mouth as a smooth continuous shape rather than
/// cycling between discrete visemes.
struct CharacterSVG: View {
    let opacity: Double
    var displayState: CharacterDisplayState = .idle
    var mouthOpenAmount: CGFloat = 0   // 0...1 from OnyxCharacter
    var isBlinking: Bool = false
    var pupilOffset: CGSize = .zero
    var censorGlyphs: String = "@#$%&!"

    private let vbW: CGFloat = 280
    private let vbH: CGFloat = 370

    var body: some View {
        Canvas { ctx, size in
            draw(ctx: ctx, size: size)
        }
    }

    // MARK: - Main drawing
    private func draw(ctx: GraphicsContext, size: CGSize) {
        let sx = size.width / vbW
        let sy = size.height / vbH
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x*sx, y: y*sy) }

        let full   = Color.white.opacity(0.78*opacity)
        let dim    = Color.white.opacity(0.55*opacity)
        let faint  = Color.white.opacity(0.38*opacity)

        // HEAD
        ctx.stroke(
            Path(ellipseIn: CGRect(x:(140-66)*sx, y:(108-72)*sy, width:132*sx, height:144*sy)),
            with: .color(full), lineWidth: 1.2*sx)
        // BROWS
        // Slanted, anime-annoyed style specifically during the tap
        // reaction — inner ends droop down toward the eyes, outer ends
        // lift up, giving a mild "unimpressed" look. Normal gentle
        // curves otherwise. First attempt at this shape — proportions
        // will likely need real on-device adjustment once actually seen.
        if displayState == .reacting {
            sl(ctx, pt(90, 70), pt(122, 80), full, 1.8*sx)
            sl(ctx, pt(158, 80), pt(190, 70), full, 1.8*sx)
        } else if displayState == .thinking {
            // Ever so slightly raised — same curve shape as normal,
            // just shifted up a few units, reading as "considering
            // something" without being a big or exaggerated change.
            sp(ctx,full,1.6*sx){p in p.move(to:pt(92,71));p.addQuadCurve(to:pt(124,69),control:pt(110,65))}
            sp(ctx,full,1.6*sx){p in p.move(to:pt(156,69));p.addQuadCurve(to:pt(188,71),control:pt(170,65))}
        } else if displayState == .speaking {
            // Subtle micro-movement synced to real speech amplitude —
            // driven by the same mouthOpenAmount already used for lip
            // sync, so brows naturally lift slightly on emphasized
            // moments rather than moving independently/randomly.
            // Deliberately small (max ~2 units) to stay natural rather
            // than exaggerated, matching how real eyebrows only
            // subtly punctuate speech, not dramatically bounce.
            let browLift = mouthOpenAmount * 2.0
            sp(ctx,full,1.6*sx){p in p.move(to:pt(92,76-browLift));p.addQuadCurve(to:pt(124,74-browLift),control:pt(110,70-browLift))}
            sp(ctx,full,1.6*sx){p in p.move(to:pt(156,74-browLift));p.addQuadCurve(to:pt(188,76-browLift),control:pt(170,70-browLift))}
        } else {
            sp(ctx,full,1.6*sx){p in p.move(to:pt(92,76));p.addQuadCurve(to:pt(124,74),control:pt(110,70))}
            sp(ctx,full,1.6*sx){p in p.move(to:pt(156,74));p.addQuadCurve(to:pt(188,76),control:pt(170,70))}
        }

        // EYES
        drawEyes(ctx, sx: sx, sy: sy, pt: pt, full: full, displayState: displayState)

        // NOSE
        sp(ctx,faint,1.1*sx){p in p.move(to:pt(135,120));p.addLine(to:pt(130,142));p.addLine(to:pt(136,145))}
        sp(ctx,faint,1.1*sx){p in p.move(to:pt(145,120));p.addLine(to:pt(150,142));p.addLine(to:pt(144,145))}

        // MOUTH
        switch displayState {
        case .errored:
            drawCensorBar(ctx, sx: sx, sy: sy)
        default:
            drawMouth(ctx, sx: sx, sy: sy)
        }

        // EARS
        sp(ctx,dim,1.2*sx){p in p.move(to:pt(74,90));p.addQuadCurve(to:pt(66,124),control:pt(62,108));p.addQuadCurve(to:pt(80,131),control:pt(70,134))}
        sp(ctx,dim,1.2*sx){p in p.move(to:pt(206,90));p.addQuadCurve(to:pt(214,124),control:pt(218,108));p.addQuadCurve(to:pt(200,131),control:pt(210,134))}
        // NECK
        sl(ctx,pt(124,178),pt(120,198),.white.opacity(0.5*opacity),1.2*sx)
        sl(ctx,pt(156,178),pt(160,198),.white.opacity(0.5*opacity),1.2*sx)
        // SHOULDERS
        sp(ctx,.white.opacity(0.7*opacity),1.4*sx){p in p.move(to:pt(120,198));p.addQuadCurve(to:pt(52,218),control:pt(84,202));p.addLine(to:pt(44,252))}
        sp(ctx,.white.opacity(0.7*opacity),1.4*sx){p in p.move(to:pt(160,198));p.addQuadCurve(to:pt(228,218),control:pt(196,202));p.addLine(to:pt(236,252))}
        sl(ctx,pt(44,252),pt(48,370),.white.opacity(0.58*opacity),1.3*sx)
        sl(ctx,pt(236,252),pt(232,370),.white.opacity(0.58*opacity),1.3*sx)
        sp(ctx,.white.opacity(0.75*opacity),1.3*sx){p in p.move(to:pt(120,198));p.addLine(to:pt(128,218));p.addLine(to:pt(112,262))}
        sp(ctx,.white.opacity(0.75*opacity),1.3*sx){p in p.move(to:pt(160,198));p.addLine(to:pt(152,218));p.addLine(to:pt(168,262))}
        sp(ctx,.white.opacity(0.65*opacity),1.2*sx){p in p.move(to:pt(120,198));p.addLine(to:pt(133,192));p.addLine(to:pt(140,206))}
        sp(ctx,.white.opacity(0.65*opacity),1.2*sx){p in p.move(to:pt(160,198));p.addLine(to:pt(147,192));p.addLine(to:pt(140,206))}
        sp(ctx,.white.opacity(0.48*opacity),1.1*sx){p in p.move(to:pt(137,206));p.addLine(to:pt(140,222));p.addLine(to:pt(143,206))}
        sp(ctx,.white.opacity(0.42*opacity),1.1*sx){p in p.move(to:pt(136,222));p.addLine(to:pt(140,290));p.addLine(to:pt(144,222))}
        sl(ctx,pt(66,254),pt(84,249),.white.opacity(0.48*opacity),1.0*sx)
        sl(ctx,pt(67,259),pt(85,254),.white.opacity(0.32*opacity),0.9*sx)
        ctx.stroke(Path(ellipseIn:CGRect(x:(140-2.5)*sx,y:(308-2.5)*sy,width:5*sx,height:5*sy)),with:.color(.white.opacity(0.32*opacity)),lineWidth:0.9*sx)
        ctx.stroke(Path(ellipseIn:CGRect(x:(140-2.5)*sx,y:(330-2.5)*sy,width:5*sx,height:5*sy)),with:.color(.white.opacity(0.25*opacity)),lineWidth:0.8*sx)
        sp(ctx,.white.opacity(0.5*opacity),1.3*sx){p in p.move(to:pt(52,218));p.addQuadCurve(to:pt(36,322),control:pt(34,268))}
        sp(ctx,.white.opacity(0.5*opacity),1.3*sx){p in p.move(to:pt(228,218));p.addQuadCurve(to:pt(244,322),control:pt(246,268))}
        sp(ctx,.white.opacity(0.48*opacity),1.1*sx){p in p.move(to:pt(36,318));p.addQuadCurve(to:pt(32,338),control:pt(30,328))}
        sl(ctx,pt(29,328),pt(44,324),.white.opacity(0.38*opacity),1.0*sx)
        sp(ctx,.white.opacity(0.48*opacity),1.1*sx){p in p.move(to:pt(244,318));p.addQuadCurve(to:pt(248,338),control:pt(250,328))}
        sl(ctx,pt(251,328),pt(236,324),.white.opacity(0.38*opacity),1.0*sx)
    }

    // MARK: - Eyes
    private func drawEyes(
        _ ctx: GraphicsContext,
        sx: CGFloat, sy: CGFloat,
        pt: (CGFloat, CGFloat) -> CGPoint,
        full: Color,
        displayState: CharacterDisplayState
    ) {
        if displayState == .reacting {
            drawNormalEyes(ctx, sx: sx, sy: sy, pt: pt, full: full)
            return
        }

        if isBlinking {
            sp(ctx, full, 1.3*sx) { p in
                p.move(to: pt(96, 106)); p.addQuadCurve(to: pt(120, 106), control: pt(108, 109))
            }
            sp(ctx, full, 1.3*sx) { p in
                p.move(to: pt(160, 106)); p.addQuadCurve(to: pt(184, 106), control: pt(172, 109))
            }
            return
        }

        drawNormalEyes(ctx, sx: sx, sy: sy, pt: pt, full: full)
    }

    private func drawNormalEyes(
        _ ctx: GraphicsContext,
        sx: CGFloat, sy: CGFloat,
        pt: (CGFloat, CGFloat) -> CGPoint,
        full: Color
    ) {
        let dx = pupilOffset.width * sx
        let dy = pupilOffset.height * sy

        ctx.stroke(Path(ellipseIn:CGRect(x:(108-17)*sx,y:(106-18)*sy,width:34*sx,height:36*sy)),with:.color(full),lineWidth:1.2*sx)
        ctx.stroke(Path(ellipseIn:CGRect(x:(108-9)*sx+dx,y:(106-9)*sy+dy,width:18*sx,height:18*sy)),with:.color(full),lineWidth:1.2*sx)
        ctx.fill(Path(ellipseIn:CGRect(x:(108-3.5)*sx+dx,y:(106-3.5)*sy+dy,width:7*sx,height:7*sy)),with:.color(full))
        ctx.fill(Path(ellipseIn:CGRect(x:(113-1.8)*sx+dx,y:(101-1.5)*sy+dy,width:3.6*sx,height:3*sy)),with:.color(.white.opacity(0.65*opacity)))
        ctx.stroke(Path(ellipseIn:CGRect(x:(172-17)*sx,y:(106-18)*sy,width:34*sx,height:36*sy)),with:.color(full),lineWidth:1.2*sx)
        ctx.stroke(Path(ellipseIn:CGRect(x:(172-9)*sx+dx,y:(106-9)*sy+dy,width:18*sx,height:18*sy)),with:.color(full),lineWidth:1.2*sx)
        ctx.fill(Path(ellipseIn:CGRect(x:(172-3.5)*sx+dx,y:(106-3.5)*sy+dy,width:7*sx,height:7*sy)),with:.color(full))
        ctx.fill(Path(ellipseIn:CGRect(x:(177-1.8)*sx+dx,y:(101-1.5)*sy+dy,width:3.6*sx,height:3*sy)),with:.color(.white.opacity(0.65*opacity)))
    }

    // MARK: - Mouth
    /// Single continuous shape that morphs between:
    /// - closed (mouthOpenAmount = 0): a flat thick line
    /// - open   (mouthOpenAmount > 0): a D-shape arc (flat ceiling, curved bottom)
    ///   where depth scales with openAmount.
    /// No discrete shape bank, no timer-driven swapping — just one form
    /// that breathes open and closed driven by the sine wave in OnyxCharacter.
    private func drawMouth(_ ctx: GraphicsContext, sx: CGFloat, sy: CGFloat) {
        let strokeColor   = Color.white.opacity(0.85 * opacity)
        let interiorColor = Color.black.opacity(0.88)

        let baseLeftX:  CGFloat = 120 * sx
        let baseRightX: CGFloat = 160 * sx
        let baseY:      CGFloat = 163 * sy

        // Maximum depth of the curved bottom (fully open)
        let maxDepth: CGFloat = 15 * sy

        // Ease-out curve — mouth opens quickly then settles, rather than
        // linearly tracking the raw amount. Real jaw movement accelerates
        // open and eases into position rather than moving at constant speed.
        let eased = 1 - pow(1 - mouthOpenAmount, 2)
        let depth = maxDepth * eased

        // Slight widening as the mouth opens — real mouths don't just
        // deepen, they widen a touch too. Kept subtle (max ~3px per side)
        // so it doesn't look like stretching.
        let widen  = 3 * sx * eased
        let leftX  = baseLeftX  - widen
        let rightX = baseRightX + widen
        let midX   = (leftX + rightX) / 2

        if depth < 0.8 * sy {
            // Essentially closed — draw as a flat line, no fill shape needed.
            var path = Path()
            path.move(to: CGPoint(x: baseLeftX, y: baseY))
            path.addLine(to: CGPoint(x: baseRightX, y: baseY))
            ctx.stroke(path, with: .color(strokeColor),
                       style: StrokeStyle(lineWidth: 1.9*sx, lineCap: .round))
            return
        }

        // D-shape — flat ceiling (top edge) with a curved bottom.
        // Depth scales linearly with mouthOpenAmount so it opens and
        // closes smoothly without snapping between discrete forms.
        var path = Path()
        path.move(to: CGPoint(x: leftX, y: baseY))
        path.addLine(to: CGPoint(x: rightX, y: baseY))
        // Right side curves down to bottom
        path.addQuadCurve(
            to:      CGPoint(x: midX,   y: baseY + depth),
            control: CGPoint(x: rightX, y: baseY + depth * 1.1)
        )
        // Bottom curves back up to left
        path.addQuadCurve(
            to:      CGPoint(x: leftX, y: baseY),
            control: CGPoint(x: leftX,  y: baseY + depth * 1.1)
        )
        path.closeSubpath()

        ctx.fill(path, with: .color(interiorColor))
        ctx.stroke(path, with: .color(strokeColor),
                   style: StrokeStyle(lineWidth: 1.3*sx, lineCap: .round, lineJoin: .round))
    }

    // MARK: - Censor bar
    private func drawCensorBar(_ ctx: GraphicsContext, sx: CGFloat, sy: CGFloat) {
        let barRect = CGRect(x: 116*sx, y: 156*sy, width: 48*sx, height: 18*sy)
        ctx.fill(
            Path(roundedRect: barRect, cornerRadius: 3*sx),
            with: .color(.white.opacity(0.85 * opacity))
        )
        let text = Text(censorGlyphs)
            .font(.system(size: 11*sx, weight: .bold, design: .monospaced))
            .foregroundColor(.black.opacity(0.85))
        ctx.draw(ctx.resolve(text), at: CGPoint(x: barRect.midX, y: barRect.midY), anchor: .center)
    }

    // MARK: Helpers
    private func sp(_ ctx: GraphicsContext,_ color: Color,_ width: CGFloat,_ build:(inout Path)->Void) {
        var path = Path(); build(&path)
        ctx.stroke(path,with:.color(color),style:StrokeStyle(lineWidth:width,lineCap:.round,lineJoin:.round))
    }
    private func sl(_ ctx: GraphicsContext,_ from: CGPoint,_ to: CGPoint,_ color: Color,_ width: CGFloat) {
        var path = Path(); path.move(to:from); path.addLine(to:to)
        ctx.stroke(path,with:.color(color),style:StrokeStyle(lineWidth:width,lineCap:.round))
    }
}

#Preview {
    OnyxCharacter(displayState: .speaking)
        .background(Color.black)
        .padding()
}


/*
import SwiftUI

// MARK: - Character Canvas
/// Pure drawing view — no state, no animation logic.
/// Receives mouthOpenAmount (0 = closed flat line, 1 = fully open arc)
/// and renders the mouth as a smooth continuous shape rather than
/// cycling between discrete visemes.
struct CharacterSVG: View {
    let opacity: Double
    var displayState: CharacterDisplayState = .idle
    var mouthOpenAmount: CGFloat = 0   // 0...1 from OnyxCharacter
    var isBlinking: Bool = false
    var pupilOffset: CGSize = .zero
    var censorGlyphs: String = "@#$%&!"

    private let vbW: CGFloat = 280
    private let vbH: CGFloat = 370

    var body: some View {
        Canvas { ctx, size in
            draw(ctx: ctx, size: size)
        }
    }

    // MARK: - Main drawing
    private func draw(ctx: GraphicsContext, size: CGSize) {
        let sx = size.width / vbW
        let sy = size.height / vbH
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x*sx, y: y*sy) }

        let full   = Color.white.opacity(0.78*opacity)
        let dim    = Color.white.opacity(0.55*opacity)
        let faint  = Color.white.opacity(0.38*opacity)

        // HEAD
        ctx.stroke(
            Path(ellipseIn: CGRect(x:(140-66)*sx, y:(108-72)*sy, width:132*sx, height:144*sy)),
            with: .color(full), lineWidth: 1.2*sx)
        // BROWS
        // Slanted, anime-annoyed style specifically during the tap
        // reaction — inner ends droop down toward the eyes, outer ends
        // lift up, giving a mild "unimpressed" look. Normal gentle
        // curves otherwise. First attempt at this shape — proportions
        // will likely need real on-device adjustment once actually seen.
        if displayState == .reacting {
            sl(ctx, pt(90, 70), pt(122, 80), full, 1.8*sx)
            sl(ctx, pt(158, 80), pt(190, 70), full, 1.8*sx)
        } else if displayState == .thinking {
            // Ever so slightly raised — same curve shape as normal,
            // just shifted up a few units, reading as "considering
            // something" without being a big or exaggerated change.
            sp(ctx,full,1.6*sx){p in p.move(to:pt(92,71));p.addQuadCurve(to:pt(124,69),control:pt(110,65))}
            sp(ctx,full,1.6*sx){p in p.move(to:pt(156,69));p.addQuadCurve(to:pt(188,71),control:pt(170,65))}
        } else {
            sp(ctx,full,1.6*sx){p in p.move(to:pt(92,76));p.addQuadCurve(to:pt(124,74),control:pt(110,70))}
            sp(ctx,full,1.6*sx){p in p.move(to:pt(156,74));p.addQuadCurve(to:pt(188,76),control:pt(170,70))}
        }

        // EYES
        drawEyes(ctx, sx: sx, sy: sy, pt: pt, full: full, displayState: displayState)

        // NOSE
        sp(ctx,faint,1.1*sx){p in p.move(to:pt(135,120));p.addLine(to:pt(130,142));p.addLine(to:pt(136,145))}
        sp(ctx,faint,1.1*sx){p in p.move(to:pt(145,120));p.addLine(to:pt(150,142));p.addLine(to:pt(144,145))}

        // MOUTH
        switch displayState {
        case .errored:
            drawCensorBar(ctx, sx: sx, sy: sy)
        default:
            drawMouth(ctx, sx: sx, sy: sy)
        }

        // EARS
        sp(ctx,dim,1.2*sx){p in p.move(to:pt(74,90));p.addQuadCurve(to:pt(66,124),control:pt(62,108));p.addQuadCurve(to:pt(80,131),control:pt(70,134))}
        sp(ctx,dim,1.2*sx){p in p.move(to:pt(206,90));p.addQuadCurve(to:pt(214,124),control:pt(218,108));p.addQuadCurve(to:pt(200,131),control:pt(210,134))}
        // NECK
        sl(ctx,pt(124,178),pt(120,198),.white.opacity(0.5*opacity),1.2*sx)
        sl(ctx,pt(156,178),pt(160,198),.white.opacity(0.5*opacity),1.2*sx)
        // SHOULDERS
        sp(ctx,.white.opacity(0.7*opacity),1.4*sx){p in p.move(to:pt(120,198));p.addQuadCurve(to:pt(52,218),control:pt(84,202));p.addLine(to:pt(44,252))}
        sp(ctx,.white.opacity(0.7*opacity),1.4*sx){p in p.move(to:pt(160,198));p.addQuadCurve(to:pt(228,218),control:pt(196,202));p.addLine(to:pt(236,252))}
        sl(ctx,pt(44,252),pt(48,370),.white.opacity(0.58*opacity),1.3*sx)
        sl(ctx,pt(236,252),pt(232,370),.white.opacity(0.58*opacity),1.3*sx)
        sp(ctx,.white.opacity(0.75*opacity),1.3*sx){p in p.move(to:pt(120,198));p.addLine(to:pt(128,218));p.addLine(to:pt(112,262))}
        sp(ctx,.white.opacity(0.75*opacity),1.3*sx){p in p.move(to:pt(160,198));p.addLine(to:pt(152,218));p.addLine(to:pt(168,262))}
        sp(ctx,.white.opacity(0.65*opacity),1.2*sx){p in p.move(to:pt(120,198));p.addLine(to:pt(133,192));p.addLine(to:pt(140,206))}
        sp(ctx,.white.opacity(0.65*opacity),1.2*sx){p in p.move(to:pt(160,198));p.addLine(to:pt(147,192));p.addLine(to:pt(140,206))}
        sp(ctx,.white.opacity(0.48*opacity),1.1*sx){p in p.move(to:pt(137,206));p.addLine(to:pt(140,222));p.addLine(to:pt(143,206))}
        sp(ctx,.white.opacity(0.42*opacity),1.1*sx){p in p.move(to:pt(136,222));p.addLine(to:pt(140,290));p.addLine(to:pt(144,222))}
        sl(ctx,pt(66,254),pt(84,249),.white.opacity(0.48*opacity),1.0*sx)
        sl(ctx,pt(67,259),pt(85,254),.white.opacity(0.32*opacity),0.9*sx)
        ctx.stroke(Path(ellipseIn:CGRect(x:(140-2.5)*sx,y:(308-2.5)*sy,width:5*sx,height:5*sy)),with:.color(.white.opacity(0.32*opacity)),lineWidth:0.9*sx)
        ctx.stroke(Path(ellipseIn:CGRect(x:(140-2.5)*sx,y:(330-2.5)*sy,width:5*sx,height:5*sy)),with:.color(.white.opacity(0.25*opacity)),lineWidth:0.8*sx)
        sp(ctx,.white.opacity(0.5*opacity),1.3*sx){p in p.move(to:pt(52,218));p.addQuadCurve(to:pt(36,322),control:pt(34,268))}
        sp(ctx,.white.opacity(0.5*opacity),1.3*sx){p in p.move(to:pt(228,218));p.addQuadCurve(to:pt(244,322),control:pt(246,268))}
        sp(ctx,.white.opacity(0.48*opacity),1.1*sx){p in p.move(to:pt(36,318));p.addQuadCurve(to:pt(32,338),control:pt(30,328))}
        sl(ctx,pt(29,328),pt(44,324),.white.opacity(0.38*opacity),1.0*sx)
        sp(ctx,.white.opacity(0.48*opacity),1.1*sx){p in p.move(to:pt(244,318));p.addQuadCurve(to:pt(248,338),control:pt(250,328))}
        sl(ctx,pt(251,328),pt(236,324),.white.opacity(0.38*opacity),1.0*sx)
    }

    // MARK: - Eyes
    private func drawEyes(
        _ ctx: GraphicsContext,
        sx: CGFloat, sy: CGFloat,
        pt: (CGFloat, CGFloat) -> CGPoint,
        full: Color,
        displayState: CharacterDisplayState
    ) {
        // Normal eyes during reacting, unconditionally — the caret ">< "
        // shape didn't read well visually and has been removed. This
        // also guarantees blink lines never show during this state
        // regardless of any leftover blink timing, rather than relying
        // on isBlinking happening to already be false at this exact
        // moment.
        if displayState == .reacting {
            drawNormalEyes(ctx, sx: sx, sy: sy, pt: pt, full: full)
            return
        }

        if isBlinking {
            sp(ctx, full, 1.3*sx) { p in
                p.move(to: pt(96, 106)); p.addQuadCurve(to: pt(120, 106), control: pt(108, 109))
            }
            sp(ctx, full, 1.3*sx) { p in
                p.move(to: pt(160, 106)); p.addQuadCurve(to: pt(184, 106), control: pt(172, 109))
            }
            return
        }

        drawNormalEyes(ctx, sx: sx, sy: sy, pt: pt, full: full)
    }

    private func drawNormalEyes(
        _ ctx: GraphicsContext,
        sx: CGFloat, sy: CGFloat,
        pt: (CGFloat, CGFloat) -> CGPoint,
        full: Color
    ) {
        let dx = pupilOffset.width * sx
        let dy = pupilOffset.height * sy

        ctx.stroke(Path(ellipseIn:CGRect(x:(108-17)*sx,y:(106-18)*sy,width:34*sx,height:36*sy)),with:.color(full),lineWidth:1.2*sx)
        ctx.stroke(Path(ellipseIn:CGRect(x:(108-9)*sx+dx,y:(106-9)*sy+dy,width:18*sx,height:18*sy)),with:.color(full),lineWidth:1.2*sx)
        ctx.fill(Path(ellipseIn:CGRect(x:(108-3.5)*sx+dx,y:(106-3.5)*sy+dy,width:7*sx,height:7*sy)),with:.color(full))
        ctx.fill(Path(ellipseIn:CGRect(x:(113-1.8)*sx+dx,y:(101-1.5)*sy+dy,width:3.6*sx,height:3*sy)),with:.color(.white.opacity(0.65*opacity)))
        ctx.stroke(Path(ellipseIn:CGRect(x:(172-17)*sx,y:(106-18)*sy,width:34*sx,height:36*sy)),with:.color(full),lineWidth:1.2*sx)
        ctx.stroke(Path(ellipseIn:CGRect(x:(172-9)*sx+dx,y:(106-9)*sy+dy,width:18*sx,height:18*sy)),with:.color(full),lineWidth:1.2*sx)
        ctx.fill(Path(ellipseIn:CGRect(x:(172-3.5)*sx+dx,y:(106-3.5)*sy+dy,width:7*sx,height:7*sy)),with:.color(full))
        ctx.fill(Path(ellipseIn:CGRect(x:(177-1.8)*sx+dx,y:(101-1.5)*sy+dy,width:3.6*sx,height:3*sy)),with:.color(.white.opacity(0.65*opacity)))
    }

    // MARK: - Mouth
    /// Single continuous shape that morphs between:
    /// - closed (mouthOpenAmount = 0): a flat thick line
    /// - open   (mouthOpenAmount > 0): a D-shape arc (flat ceiling, curved bottom)
    ///   where depth scales with openAmount.
    /// No discrete shape bank, no timer-driven swapping — just one form
    /// that breathes open and closed driven by the sine wave in OnyxCharacter.
    private func drawMouth(_ ctx: GraphicsContext, sx: CGFloat, sy: CGFloat) {
        let strokeColor   = Color.white.opacity(0.85 * opacity)
        let interiorColor = Color.black.opacity(0.88)

        let baseLeftX:  CGFloat = 120 * sx
        let baseRightX: CGFloat = 160 * sx
        let baseY:      CGFloat = 163 * sy

        // Maximum depth of the curved bottom (fully open)
        let maxDepth: CGFloat = 15 * sy

        // Ease-out curve — mouth opens quickly then settles, rather than
        // linearly tracking the raw amount. Real jaw movement accelerates
        // open and eases into position rather than moving at constant speed.
        let eased = 1 - pow(1 - mouthOpenAmount, 2)
        let depth = maxDepth * eased

        // Slight widening as the mouth opens — real mouths don't just
        // deepen, they widen a touch too. Kept subtle (max ~3px per side)
        // so it doesn't look like stretching.
        let widen  = 3 * sx * eased
        let leftX  = baseLeftX  - widen
        let rightX = baseRightX + widen
        let midX   = (leftX + rightX) / 2

        if depth < 0.8 * sy {
            // Essentially closed — draw as a flat line, no fill shape needed.
            var path = Path()
            path.move(to: CGPoint(x: baseLeftX, y: baseY))
            path.addLine(to: CGPoint(x: baseRightX, y: baseY))
            ctx.stroke(path, with: .color(strokeColor),
                       style: StrokeStyle(lineWidth: 1.9*sx, lineCap: .round))
            return
        }

        // D-shape — flat ceiling (top edge) with a curved bottom.
        // Depth scales linearly with mouthOpenAmount so it opens and
        // closes smoothly without snapping between discrete forms.
        var path = Path()
        path.move(to: CGPoint(x: leftX, y: baseY))
        path.addLine(to: CGPoint(x: rightX, y: baseY))
        // Right side curves down to bottom
        path.addQuadCurve(
            to:      CGPoint(x: midX,   y: baseY + depth),
            control: CGPoint(x: rightX, y: baseY + depth * 1.1)
        )
        // Bottom curves back up to left
        path.addQuadCurve(
            to:      CGPoint(x: leftX, y: baseY),
            control: CGPoint(x: leftX,  y: baseY + depth * 1.1)
        )
        path.closeSubpath()

        ctx.fill(path, with: .color(interiorColor))
        ctx.stroke(path, with: .color(strokeColor),
                   style: StrokeStyle(lineWidth: 1.3*sx, lineCap: .round, lineJoin: .round))
    }

    // MARK: - Censor bar
    private func drawCensorBar(_ ctx: GraphicsContext, sx: CGFloat, sy: CGFloat) {
        let barRect = CGRect(x: 116*sx, y: 156*sy, width: 48*sx, height: 18*sy)
        ctx.fill(
            Path(roundedRect: barRect, cornerRadius: 3*sx),
            with: .color(.white.opacity(0.85 * opacity))
        )
        let text = Text(censorGlyphs)
            .font(.system(size: 11*sx, weight: .bold, design: .monospaced))
            .foregroundColor(.black.opacity(0.85))
        ctx.draw(ctx.resolve(text), at: CGPoint(x: barRect.midX, y: barRect.midY), anchor: .center)
    }

    // MARK: Helpers
    private func sp(_ ctx: GraphicsContext,_ color: Color,_ width: CGFloat,_ build:(inout Path)->Void) {
        var path = Path(); build(&path)
        ctx.stroke(path,with:.color(color),style:StrokeStyle(lineWidth:width,lineCap:.round,lineJoin:.round))
    }
    private func sl(_ ctx: GraphicsContext,_ from: CGPoint,_ to: CGPoint,_ color: Color,_ width: CGFloat) {
        var path = Path(); path.move(to:from); path.addLine(to:to)
        ctx.stroke(path,with:.color(color),style:StrokeStyle(lineWidth:width,lineCap:.round))
    }
}

#Preview {
    OnyxCharacter(displayState: .speaking)
        .background(Color.black)
        .padding()
}
*/
