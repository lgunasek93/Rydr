import SwiftUI
import SwiftData

/// Form sheet to add or edit a vehicle in the local garage with paint customization.
struct VehicleEditSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var vehicleToEdit: Vehicle?

    @State private var make: String = ""
    @State private var model: String = ""
    @State private var yearString: String = ""
    @State private var trim: String = ""
    @State private var drivetrain: String = "RWD"
    @State private var nickname: String = ""
    @State private var selectedColorHex: String = Theme.vehiclePaints[0].hex

    private let drivetrains = ["RWD", "AWD", "FWD", "Other"]

    private var isFormValid: Bool {
        !make.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Vehicle Information") {
                    TextField("Make (e.g. Porsche, Mazda)", text: $make)
                    TextField("Model (e.g. 911, Miata)", text: $model)
                    TextField("Year (e.g. 2021)", text: $yearString)
                        .keyboardType(.numberPad)
                    TextField("Trim (e.g. GT3, Club, Base)", text: $trim)
                }

                Section("Exterior Paint") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(Theme.vehiclePaints) { paint in
                                Button {
                                    selectedColorHex = paint.hex
                                } label: {
                                    VStack(spacing: 6) {
                                        ZStack {
                                            Circle()
                                                .fill(paint.color)
                                                .frame(width: 38, height: 38)
                                                .overlay(
                                                    Circle()
                                                        .stroke(Color.white.opacity(0.3), lineWidth: 1)
                                                )
                                                .shadow(color: .black.opacity(0.2), radius: 2)

                                            if selectedColorHex == paint.hex {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 14, weight: .bold))
                                                    .foregroundStyle(
                                                        paint.hex == "E5E4DE" || paint.hex == "FFCC00" ? .black : .white
                                                    )
                                            }
                                        }

                                        Text(paint.name)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(selectedColorHex == paint.hex ? .primary : .secondary)
                                            .lineLimit(1)
                                    }
                                    .frame(width: 66)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }

                Section("Configuration") {
                    Picker("Drivetrain", selection: $drivetrain) {
                        ForEach(drivetrains, id: \.self) { Text($0).tag($0) }
                    }
                }

                Section("Personal Details") {
                    TextField("Nickname (optional)", text: $nickname)
                }
            }
            .navigationTitle(vehicleToEdit == nil ? "Add Vehicle" : "Edit Vehicle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: saveVehicle)
                        .disabled(!isFormValid)
                }
            }
            .onAppear {
                if let v = vehicleToEdit {
                    make = v.make
                    model = v.model
                    yearString = v.year != nil ? String(v.year!) : ""
                    trim = v.trim ?? ""
                    drivetrain = v.drivetrain ?? "RWD"
                    nickname = v.nickname ?? ""
                    selectedColorHex = v.colorHex ?? Theme.vehiclePaints[0].hex
                }
            }
        }
    }

    private func saveVehicle() {
        let cleanMake = make.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTrim = trim.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedYear = Int(yearString.trimmingCharacters(in: .whitespacesAndNewlines))

        if let v = vehicleToEdit {
            v.make = cleanMake
            v.model = cleanModel
            v.year = parsedYear
            v.trim = cleanTrim.isEmpty ? nil : cleanTrim
            v.drivetrain = drivetrain
            v.nickname = cleanNickname.isEmpty ? nil : cleanNickname
            v.colorHex = selectedColorHex
        } else {
            let newVehicle = Vehicle(
                make: cleanMake,
                model: cleanModel,
                year: parsedYear,
                trim: cleanTrim.isEmpty ? nil : cleanTrim,
                drivetrain: drivetrain,
                nickname: cleanNickname.isEmpty ? nil : cleanNickname,
                colorHex: selectedColorHex
            )
            context.insert(newVehicle)
        }

        try? context.save()
        dismiss()
    }
}
