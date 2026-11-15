import Testing
import Foundation
@testable import booklist

@Suite("ItemPreviewView.photos")
struct ItemPreviewTests {

    @Test("The chosen photo comes first, then the page's other photos in order")
    func selectedFirst() {
        let photos = ItemPreviewView.photos(selected: "https://shop.example/b.jpg",
                                            candidates: ["https://shop.example/a.jpg", "https://shop.example/b.jpg",
                                                         "https://shop.example/c.jpg"])
        #expect(photos.map(\.absoluteString) == ["https://shop.example/b.jpg", "https://shop.example/a.jpg",
                                                 "https://shop.example/c.jpg"])
    }

    @Test("A saved (local) photo leads, followed by every web candidate")
    func localSelection() {
        let photos = ItemPreviewView.photos(selected: "file:///tmp/saved.jpg",
                                            candidates: ["https://shop.example/a.jpg"])
        #expect(photos.map(\.absoluteString) == ["file:///tmp/saved.jpg", "https://shop.example/a.jpg"])
    }

    @Test("No chosen photo: just the candidates; nothing at all: empty (no gallery shown)")
    func noSelection() {
        #expect(ItemPreviewView.photos(selected: nil, candidates: ["https://shop.example/a.jpg"]).count == 1)
        #expect(ItemPreviewView.photos(selected: nil, candidates: []).isEmpty)
    }
}
