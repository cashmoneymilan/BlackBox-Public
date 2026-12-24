import TVServices

// The household screen never reveals the active profile, library or private artwork.
final class ShelfProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent(completionHandler: @escaping (TVTopShelfContent?) -> Void) {
        let items = ["Home", "Live", "Library"].map { page -> TVTopShelfSectionedItem in
            let item = TVTopShelfSectionedItem(identifier: page)
            item.title = page
            item.imageShape = .hdtv
            if let icon = Bundle.main.url(forResource: "BlackBox", withExtension: "png") {
                item.setImageURL(icon, for: .screenScale1x)
                item.setImageURL(icon, for: .screenScale2x)
            }
            item.displayAction = TVTopShelfAction(url: URL(string:"blackboxtv://" + page.lowercased())!)
            return item
        }
        let section = TVTopShelfItemCollection(items: items)
        section.title = "BlackBox"
        completionHandler(TVTopShelfSectionedContent(sections:[section]))
    }
}
