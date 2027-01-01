//
//  ContactSheetOptionsSheet.swift
//  Image Crawler
//
//  The small options sheet shown before a contact sheet is built: how many
//  columns go on a page and which paper size the PDF uses.
//

import SwiftUI

struct ContactSheetOptionsSheet: View {
    let onExport: (ContactSheetLayout) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var layout: ContactSheetLayout = .standard

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Columns", selection: $layout.columns) {
                        ForEach(ContactSheetLayout.columnOptions, id: \.self) { count in
                            Text("\(count)").tag(count)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker("Paper size", selection: $layout.paper) {
                        ForEach(ContactSheetPaper.allCases) { paper in
                            Text(paper.rawValue).tag(paper)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Layout")
                } footer: {
                    Text("\(layout.columns) columns of \(ContactSheetLayout.rows) rows put \(layout.imagesPerPage) images on each \(layout.paper.rawValue) page.")
                }
            }
            .navigationTitle("Contact sheet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Export") {
                        let chosen = layout
                        dismiss()
                        onExport(chosen)
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.height(300)])
    }
}
