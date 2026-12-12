
import SwiftUI

struct CreateGroupView: View {
    let firebaseService = FirebaseService.shared
    @Environment(\.dismiss) private var dismiss
    
    var onGroupCreated: ((PokerGroup) -> Void)?
    
    @State private var groupName = ""
    @State private var displayName = ""
    @State private var selectedCurrency: CurrencyOption = .ILS
    @State private var defaultBuyInText = ""
    @State private var isCreating = false
    @State private var createdGroup: PokerGroup?
    @State private var errorMessage: String?
    @FocusState private var focusedField: Field?
    
    private enum Field: Hashable {
        case groupName, displayName, buyIn
    }
    
    init(onGroupCreated: ((PokerGroup) -> Void)? = nil) {
        self.onGroupCreated = onGroupCreated
    }
    
    var body: some View {
        Group {
            if let group = createdGroup {
                // Success — show group code
                groupCreatedView(group: group)
            } else {
                createFormView
            }
        }
        .appSheet(title: createdGroup == nil ? "Create Group" : "Group Created",
                  cancelTitle: createdGroup == nil ? "Cancel" : "Done")
    }
    
    // MARK: - Create Form
    
    private var createFormView: some View {
        ScrollView {
            VStack(spacing: 28) {
                Text("Give your poker group a name\nand set preferences")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 20)
            
            // Input Fields
            VStack(spacing: 16) {
                // Group Name
                VStack(alignment: .leading, spacing: 6) {
                    Text("Group Name")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                    
                    TextField("Group Name", text: $groupName, prompt: Text("e.g. Friday Night Poker").foregroundColor(AppTheme.textSecondary))
                        .focused($focusedField, equals: .groupName)
                        .submitLabel(.next)
                        .onSubmit { focusedField = .displayName }
                        .foregroundStyle(.white)
                        .padding()
                        .background(Color.white.opacity(0.08))
                        .cornerRadius(12)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(AppTheme.accent.opacity(0.3), lineWidth: 1)
                        )
                        .onChange(of: groupName) { _, newValue in
                            if newValue.count > 30 { groupName = String(newValue.prefix(30)) }
                        }
                }
                
                // Display Name
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your Display Name")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                    
                    TextField("Your Display Name", text: $displayName, prompt: Text("e.g. Dana").foregroundColor(AppTheme.textSecondary))
                        .focused($focusedField, equals: .displayName)
                        .submitLabel(.done)
                        .onSubmit { focusedField = nil }
                        .foregroundStyle(.white)
                        .padding()
                        .background(Color.white.opacity(0.08))
                        .cornerRadius(12)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(AppTheme.accent.opacity(0.3), lineWidth: 1)
                        )
                        .onChange(of: displayName) { _, newValue in
                            if newValue.count > 30 { displayName = String(newValue.prefix(30)) }
                        }
                }
                
                // Currency Picker
                VStack(alignment: .leading, spacing: 6) {
                    Text("Currency")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                    
                    HStack(spacing: 10) {
                        ForEach(CurrencyOption.allCases) { option in
                            Button {
                                withAnimation(.spring(response: 0.3)) {
                                    selectedCurrency = option
                                }
                            } label: {
                                VStack(spacing: 4) {
                                    Text(option.symbol)
                                        .font(.title2.bold())
                                    Text(option.rawValue)
                                        .font(.caption2)
                                }
                                .foregroundStyle(selectedCurrency == option ? .black : .white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill(selectedCurrency == option ? AppTheme.accent : Color.white.opacity(0.08))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(selectedCurrency == option ? Color.clear : AppTheme.accent.opacity(0.2), lineWidth: 1)
                                )
                            }
                        }
                    }
                }
                
                // Default Buy-In (optional)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Default Buy-In (optional)")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                    
                    HStack {
                        Text(selectedCurrency.symbol)
                            .foregroundStyle(AppTheme.accent)
                            .fontWeight(.bold)
                        
                        TextField("Default Buy-In", text: $defaultBuyInText, prompt: Text("e.g. 50").foregroundColor(AppTheme.textSecondary))
                            .keyboardType(.decimalPad)
                            .focused($focusedField, equals: .buyIn)
                            .foregroundStyle(.white)
                    }
                    .padding()
                    .background(Color.white.opacity(0.08))
                    .cornerRadius(12)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(AppTheme.accent.opacity(0.3), lineWidth: 1)
                    )
                }
            }
            .padding(.horizontal, 24)
            
            // Error
            if let error = errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            
            // Create Button
            Button {
                createGroup()
            } label: {
                HStack {
                    if isCreating {
                        ProgressView().tint(.black)
                    } else {
                        Image(systemName: "plus.circle.fill")
                        Text("Create Group")
                    }
                }
                .font(.headline)
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(canCreate ? AppTheme.accent : Color.gray.opacity(0.3))
                )
            }
            .disabled(!canCreate || isCreating)
            .padding(.horizontal, 24)
            }
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focusedField = nil }
                    .fontWeight(.semibold)
            }
        }
    }
    
    // MARK: - Success View
    
    private func groupCreatedView(group: PokerGroup) -> some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(.green)
                    
                    Text("Group Created!")
                        .font(.title.bold())
                        .foregroundStyle(.white)
                    
                    Text("Invite your friends with this code")
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .padding(.top, 24)
                
                InviteCard(code: group.groupId, kind: .group(name: group.name))
                    .padding(.horizontal, 24)
                
                AccentButton(title: "Go to Group", icon: "arrow.right") {
                    if let callback = onGroupCreated {
                        callback(group)
                    } else {
                        dismiss()
                    }
                }
                .padding(.bottom, 40)
            }
        }
    }
    
    // MARK: - Helpers
    
    private var canCreate: Bool {
        !groupName.trimmingCharacters(in: .whitespaces).isEmpty &&
        !displayName.trimmingCharacters(in: .whitespaces).isEmpty
    }
    
    private func createGroup() {
        guard canCreate else { return }
        focusedField = nil
        isCreating = true
        errorMessage = nil
        
        let buyIn = Double(defaultBuyInText.trimmingCharacters(in: .whitespaces))
        
        firebaseService.createGroup(
            name: groupName.trimmingCharacters(in: .whitespaces),
            displayName: displayName.trimmingCharacters(in: .whitespaces),
            currency: selectedCurrency,
            defaultBuyIn: buyIn
        ) { result in
            isCreating = false
            switch result {
            case .success(let group):
                withAnimation {
                    createdGroup = group
                }
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
    }
}
