import SwiftUI

struct PlayerRow: View {
    let name: String
    let detail: String
    let amount: String?
    let isPositive: Bool
    /// Smaller text under the amount, e.g. "Out ₪150"
    var secondaryAmount: String? = nil
    /// Small capsule shown next to the name, e.g. "OUT"
    var badge: String? = nil
    
    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(AppTheme.cardBackground)
                    .stroke(AppTheme.accent.opacity(0.3), lineWidth: 1)
                    .frame(width: 44, height: 44)
                
                Text(name.prefix(1))
                    .foregroundStyle(AppTheme.textPrimary)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
            }
            
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(name)
                        .foregroundStyle(AppTheme.textPrimary)
                        .font(.headline)
                        .lineLimit(1)
                    
                    if let badge {
                        Text(badge)
                            .font(.caption2.bold())
                            .foregroundStyle(AppTheme.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(AppTheme.accent.opacity(0.12))
                            .clipShape(Capsule())
                            .fixedSize()
                    }
                }
                
                Text(detail)
                    .foregroundStyle(AppTheme.textSecondary)
                    .font(.caption)
                    .lineLimit(1)
            }
            
            Spacer(minLength: 8)
            
            if amount != nil || secondaryAmount != nil {
                VStack(alignment: .trailing, spacing: 2) {
                    if let amount {
                        Text(amount)
                            .foregroundStyle(isPositive ? AppTheme.profit : AppTheme.loss)
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .lineLimit(1)
                    }
                    if let secondaryAmount {
                        Text(secondaryAmount)
                            .foregroundStyle(AppTheme.textSecondary)
                            .font(.caption)
                            .lineLimit(1)
                    }
                }
                .fixedSize()
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(AppTheme.cardBackground.opacity(0.5))
        .cornerRadius(12)
    }
}

#Preview {
    ZStack {
        AppTheme.background.ignoresSafeArea()
        VStack {
            PlayerRow(name: "Dan Rus", detail: "Buy-in: ₪500", amount: "+₪200", isPositive: true)
            PlayerRow(name: "Michal", detail: "Buy-in: ₪300", amount: "-₪50", isPositive: false)
            PlayerRow(name: "Avi", detail: "1 buy-in", amount: "+₪50", isPositive: true, secondaryAmount: "Out ₪150", badge: "OUT")
        }
        .padding()
    }
}
