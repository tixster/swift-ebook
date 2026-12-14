public import EBOOKCore

extension FB2 {
    public func addingStylesheet(_ sheet: BookStylesheet) throws -> Self {
        try addingStylesheet(sheet.css)
    }
}

extension FB2.Builder {
    @discardableResult
    public func addStylesheet(_ sheet: BookStylesheet) -> Self {
        addStylesheet(sheet.css)
    }
}
