import SwiftUI

struct PastActivitiesSheet: View {
    let events: [ActivityEvent]
    let currencySymbol: String
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(events.enumerated()), id: \.offset) { index, event in
                    HStack(alignment: .top, spacing: 16) {
                        Text(event.time.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                            .frame(width: 90, alignment: .trailing)
                            .padding(.top, 2)
                        
                        // Timeline dot & line
                        VStack(spacing: 0) {
                            if index == events.count - 1 {
                                PulseDot()
                                    .padding(.top, 2)
                            } else {
                                Circle()
                                    .fill(AppTheme.accent)
                                    .frame(width: 12, height: 12)
                                    .shadow(color: AppTheme.accent.opacity(0.8), radius: 4)
                            }
                            
                            if index < events.count - 1 {
                                Rectangle()
                                    .fill(AppTheme.accent.opacity(0.6))
                                    .frame(width: 2)
                                    .padding(.vertical, 2)
                            }
                        }
                        // Same column width for the last (pulsing, smaller)
                        // dot, so its text lines up with the rows above
                        .frame(width: 12)
                        
                        // Event content
                        Text(event.attributedDescription(currencySymbol: currencySymbol))
                            .font(.subheadline)
                            .foregroundStyle(.white)
                            .padding(.bottom, index == events.count - 1 ? 0 : 32)
                        
                        Spacer()
                    }
                }
            }
            .padding()
        }
        .appSheet(title: "Past Activities", cancelTitle: "Done")
    }
}
