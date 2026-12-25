import Foundation
import Testing
@testable import FreefallApp

struct WidgetDockTests {
    @Test func dragPosition() {
        let f = CGRect(x: -1280, y: 0, width: 1280, height: 800)
        for expanded in [true, false] {
            for active in [true, false] {
                for x: CGFloat in [-1, 0.35, 2] {
                    let r = WidgetDock.top.rect(in: f, expanded: expanded, active: active, horizontal: x)
                    #expect(f.contains(r))
                    if x == 0.35 { #expect(abs(r.midX - (f.minX + x*f.width)) <= 1) }
                }
            }
        }
    }
    @Test func placement() {
        for f in [CGRect(x: 0, y: 0, width: 5120, height: 1440), CGRect(x: -1280, y: 20, width: 1280, height: 700)] {
            let places = WidgetDock.allCases.map { $0.rect(in: f, expanded: false) }
            #expect(places.count == 8)
            for d in WidgetDock.allCases {
                let a = d.rect(in: f, expanded: false)
                let b = d.rect(in: f, expanded: true)
                let star = d.rect(in: f, expanded: false, active: true)
                #expect(star.size == CGSize(width: 128, height: 126))
                #expect(f.contains(star))
                #expect(star.minX == a.minX || star.maxX == a.maxX || star.midX == a.midX)
                #expect(f.contains(a) && f.contains(b))
                #expect(a.minY == b.minY)
                #expect(places.filter { $0 == a }.count == 1)
                #expect(a.minX == b.minX || a.maxX == b.maxX || a.midX == b.midX)
            }
            #expect(WidgetDock.top.rect(in: f, expanded: false).midX == f.midX)
        }
    }
}

struct AnswerLayoutTests {
    /// A sentence stays on one line while it fits, and the card grows with the answer.
    @Test func theCardFitsItsWords() {
        #expect(AnswerLayout.sentences("검색했어요. 창을 열었어요.\n\n결과는 3.14입니다.") == "검색했어요.\n창을 열었어요.\n결과는 3.14입니다.")
        #expect(AnswerLayout.sentences("  \n ").isEmpty)
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 900)
        let one = AnswerLayout.card("트랙패드의 탭하여 클릭하기가 꺼져 있어서 켜고, 확인까지 마쳤습니다.", in: screen)
        let short = AnswerLayout.card("켰습니다.", in: screen)
        #expect(one.size.height == short.size.height && one.size.width > short.size.width)
        let three = AnswerLayout.card("하나\n둘\n셋", in: screen)
        #expect(three.size.height > one.size.height && !three.scrolls)
        let long = AnswerLayout.card(String(repeating: "긴 문장입니다. ", count: 600), in: screen)
        #expect(long.scrolls && long.size.height == 450 && long.size.width <= 1512 * 0.8 + 6)
    }
    @Test func compactAnswersOnly() {
        #expect(!AnswerLayout.shows("듣는 중"))
        #expect(!AnswerLayout.shows("내 요청"))
        #expect(AnswerLayout.shows("답변"))
        #expect(AnswerLayout.shows("오류"))
    }
    @Test func nearActionOrBottom() {
        let screen = CGRect(x: -1440, y: 20, width: 1440, height: 900)
        let size = CGSize(width: 586, height: 120)
        for d in WidgetDock.allCases {
            let widget = d.rect(in: screen, expanded: false)
            for pt: CGPoint? in [nil, .zero, CGPoint(x: -6, y: 915), CGPoint(x: -800, y: 460)] {
                let r = AnswerLayout.rect(frame: screen, point: pt, widget: widget, size: size)
                #expect(screen.contains(r))
                #expect(!r.intersects(widget))
                if pt == nil || pt == .zero {
                    #expect(r.midX == screen.midX)
                    #expect(r.midY < screen.midY)
                } else if let pt {
                    #expect(!r.contains(pt))
                    #expect(abs(r.midY - pt.y) < 150)
                }
            }
        }
    }
}
