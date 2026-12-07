import SwiftUI
import SceneKit
import UIKit
import ChaiCore

struct ExpandedPuzzleView: View {
    let game: GameID
    @EnvironmentObject private var model: AppModel
    @State private var cross = false
    @State private var selected: Int?
    private var state: ExpandedGameState? { model.expandedGames[game]?.state }
    private var active: Bool { model.sessionIsPlaying(game) }
    var body: some View {
        ScrollView {
            VStack(spacing:18) {
                HStack {
                    GameArtwork(game:game,size:46)
                    Text(model.gameTitle(game)).font(.headline)
                    Spacer()
                    Text(model.t("expanded.moves",state?.moves ?? 0)).monospacedDigit().font(.subheadline)
                }
                switch state {
                case .nonogram(let board): nonogram(board)
                case .kakuro(let board): kakuro(board)
                case .klotski(let board): klotski(board)
                case .arrowCube(let board): ArrowCubePuzzle(board: board, game: game, active: active)
                default: EmptyView()
                }
            }.padding(16).frame(maxWidth:680).frame(maxWidth:.infinity)
        }.onChange(of:active) { _,playing in if !playing { selected = nil } }
    }
    private func nonogram(_ board: NonogramBoard) -> some View {
        let rowWidth = CGFloat(max(70,(board.rowClues.map { $0.map(String.init).joined(separator:" ").count }.max() ?? 0)*7+12))
        let columnHeight = CGFloat(max(60,(board.columnClues.map(\.count).max() ?? 0)*16+8))
        return VStack(spacing:16) {
            Picker(model.t("expanded.nonogram.tool"),selection:$cross) {
                Text(model.t("expanded.nonogram.fill")).tag(false)
                Text(model.t("expanded.nonogram.cross")).tag(true)
            }.pickerStyle(.segmented).accessibilityIdentifier("nonogram.tools")
            ZoomBoard(size:CGSize(width:rowWidth+CGFloat(board.size*32),height:columnHeight+CGFloat(board.size*32)),inputEnabled:active,
                      accessibilityHidden:!active,identifier:"nonogram.zoomBoard") {
                VStack(spacing:0) {
                    HStack(alignment:.bottom,spacing:0) {
                        Color.clear.frame(width:rowWidth,height:columnHeight)
                        ForEach(0..<board.size,id:\.self) { column in
                            Text(board.columnClues[column].map(String.init).joined(separator:"\n"))
                                .font(.system(size:11,weight:.bold,design:.rounded)).monospacedDigit()
                                .foregroundStyle(GameMaterial.ivory).multilineTextAlignment(.center)
                                .lineSpacing(2).frame(width:32,height:columnHeight-4,alignment:.bottom).padding(.bottom,4)
                        }
                    }.frame(height:columnHeight)
                    ForEach(0..<board.size,id:\.self) { row in
                        HStack(spacing:0) {
                            Text(board.rowClues[row].map(String.init).joined(separator:" ")).font(.system(size:11,weight:.bold,design:.rounded))
                                .monospacedDigit().foregroundStyle(GameMaterial.ivory).frame(width:rowWidth-4,alignment:.trailing).padding(.trailing,4)
                            ForEach(0..<board.size,id:\.self) { column in nonogramCell(board,index:row*board.size+column) }
                        }.frame(height:32)
                    }
                }.background(GameMaterial.navy)
            }.frame(height:min(620,columnHeight+CGFloat(board.size*32)))
                .background(GameBoardSurface(game:game,cornerRadius:16))
            Text(model.t("expanded.nonogram.help")).font(.caption).foregroundStyle(.secondary)
        }
    }
    private func nonogramCell(_ board: NonogramBoard,index: Int) -> some View {
        Button {
            _ = model.editExpanded(game) { state in
                guard case .nonogram(var b) = state, b.mark(index,crossed:cross) else { return false }; state = .nonogram(b); return true
            }
        } label: {
            ZStack {
                Rectangle().fill(board.marks[index]==1 ? GameMaterial.gold : GameMaterial.ivory)
                if board.marks[index] == -1 { Image(systemName:"xmark").font(.system(size:15,weight:.semibold)).foregroundStyle(GameMaterial.ink) }
                Rectangle().strokeBorder(GameMaterial.ink.opacity(index%board.size%5==0 ? 0.65 : 0.22),lineWidth:1)
            }.frame(width:32,height:32).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!active).accessibilityHidden(!active)
            .accessibilityLabel(model.t("expanded.cell",index/board.size+1,index%board.size+1))
            .accessibilityValue(model.t(board.marks[index]==1 ? "expanded.nonogram.filled" : board.marks[index] == -1 ? "expanded.nonogram.crossed" : "expanded.empty"))
            .accessibilityIdentifier("nonogram.cell.\(index)")
    }
    private func kakuro(_ board: KakuroBoard) -> some View {
        VStack(spacing:16) {
            ZoomBoard(size:CGSize(width:board.size*44,height:board.size*44),inputEnabled:active,
                      accessibilityHidden:!active,identifier:"kakuro.zoomBoard") {
                VStack(spacing:0) {
                    ForEach(0..<board.size,id:\.self) { row in
                        HStack(spacing:0) { ForEach(0..<board.size,id:\.self) { column in kakuroCell(board,index:row*board.size+column) } }
                    }
                }.background(GameMaterial.navy)
            }.frame(height:CGFloat(board.size*44+12)).background(GameBoardSurface(game:game,cornerRadius:16))
            Text(model.t("expanded.kakuro.selection")).font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:5),spacing:10) {
                ForEach(1...9,id:\.self) { digit in digitButton(digit,board:board) }
                Button { enterKakuro(0) } label: { Image(systemName:"eraser").frame(maxWidth:.infinity,minHeight:48) }
                    .buttonStyle(.bordered).disabled(selected==nil).accessibilityLabel(model.t("sudoku.erase"))
                    .accessibilityIdentifier("kakuro.erase")
            }
        }
    }
    @ViewBuilder private func kakuroCell(_ board: KakuroBoard,index: Int) -> some View {
        if board.solution[index] == -1 {
            ZStack {
                Rectangle().fill(GameMaterial.navy)
                let runs = board.runs.filter{$0.clueIndex==index}
                if !runs.isEmpty {
                    Path { p in p.move(to:.zero); p.addLine(to:CGPoint(x:44,y:44)) }.stroke(GameMaterial.gold.opacity(0.7),lineWidth:1)
                    if let across = runs.first(where:{$0.horizontal}) { Text(String(across.total)).font(.system(size:11,weight:.bold)).foregroundStyle(GameMaterial.ivory).offset(x:10,y:-10) }
                    if let down = runs.first(where:{!$0.horizontal}) { Text(String(down.total)).font(.system(size:11,weight:.bold)).foregroundStyle(GameMaterial.ivory).offset(x:-10,y:10) }
                }
            }.frame(width:44,height:44).accessibilityElement(children:.combine)
        } else {
            Button { selected = index; model.feedback(for:game) } label: {
                Text(board.cells[index]==0 ? " " : String(board.cells[index]))
                    .font(.system(size:23,weight:board.givens[index]>0 ? .bold : .medium,design:.rounded))
                    .foregroundStyle(board.givens[index]>0 ? GameMaterial.ink : Color.blue)
                    .frame(width:44,height:44).background(GameTileSurface(game:game,selected:selected==index,cornerRadius:3))
            }.buttonStyle(.plain).disabled(!active || board.givens[index]>0).accessibilityHidden(!active)
                .accessibilityLabel(model.t("expanded.cell",index/board.size+1,index%board.size+1))
                .accessibilityValue(board.cells[index]==0 ? model.t("expanded.empty") : String(board.cells[index]))
                .accessibilityIdentifier("kakuro.cell.\(index)")
        }
    }
    private func digitButton(_ digit: Int,board: KakuroBoard) -> some View {
        Button { enterKakuro(digit) } label: {
            Text(String(digit)).font(.title2.weight(.semibold)).frame(maxWidth:.infinity,minHeight:48)
        }.buttonStyle(.bordered).disabled(selected==nil).accessibilityIdentifier("kakuro.digit.\(digit)")
    }
    private func enterKakuro(_ value: Int) {
        guard let selected else { return }
        _ = model.editExpanded(game) { state in
            guard case .kakuro(var b) = state, b.enter(value,at:selected) else { return false }; state = .kakuro(b); return true
        }
    }
    private func klotski(_ board: KlotskiBoard) -> some View {
        VStack(spacing:18) {
            GeometryReader { proxy in
                let unit = proxy.size.width/4
                ZStack(alignment:.topLeading) {
                    GameBoardSurface(game:game,cornerRadius:14)
                    ForEach(board.pieces) { piece in
                        Button { selected = piece.id } label: {
                            Text(piece.id==0 ? model.t("expanded.klotski.goal") : "\(piece.id)")
                                .font(piece.id==0 ? .title3.bold() : .title2.bold()).foregroundStyle(GameMaterial.ink)
                                .frame(width:CGFloat(piece.width)*unit-6,height:CGFloat(piece.height)*unit-6)
                                .background(GameTileSurface(game:game,selected:selected==piece.id,cornerRadius:12))
                        }.buttonStyle(.plain).offset(x:CGFloat(piece.x)*unit+3,y:CGFloat(piece.y)*unit+3)
                            .accessibilityLabel(model.t("expanded.klotski.piece",piece.id+1))
                            .accessibilityIdentifier("klotski.piece.\(piece.id)")
                            .simultaneousGesture(DragGesture(minimumDistance:16).onEnded { value in
                                selected = piece.id
                                let dx = abs(value.translation.width)>abs(value.translation.height) ? (value.translation.width>0 ? 1 : -1) : 0
                                let dy = dx==0 ? (value.translation.height>0 ? 1 : -1) : 0
                                moveKlotski(piece.id,dx:dx,dy:dy)
                            })
                    }
                }
            }.aspectRatio(4.0/5,contentMode:.fit).frame(maxWidth:440)
            Text(model.t("expanded.klotski.help")).font(.caption).foregroundStyle(.secondary)
            HStack(spacing:12) {
                ForEach(ArcadeDirection.allCases,id:\.self) { direction in
                    Button { if let selected { moveKlotski(selected,dx:direction.dx,dy:direction.dy) } } label: {
                        Image(systemName:["arrow.up","arrow.right","arrow.down","arrow.left"][direction.rawValue]).frame(minWidth:48,minHeight:48)
                    }.buttonStyle(.bordered).disabled(selected==nil)
                        .accessibilityLabel(model.t("expanded.direction.\(direction.rawValue)"))
                        .accessibilityIdentifier("klotski.move.\(direction.rawValue)")
                }
            }
        }
    }
    private func moveKlotski(_ id: Int,dx: Int,dy: Int) {
        _ = model.editExpanded(game) { state in
            guard case .klotski(var b) = state, b.move(id,dx:dx,dy:dy) else { return false }; state = .klotski(b); return true
        }
    }
}

 
/// SceneKit renders and depth-tests the original voxel geometry. The built-in
/// camera controller handles orbit and pinch; a separate tap recognizer is
/// the only gesture allowed to remove a piece.
private struct ArrowCubeScene: UIViewRepresentable {
    let board: ArrowCubeBoard
    let active: Bool
    let reducedMotion: Bool
    let onTap: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = SCNScene()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.allowsCameraControl = true
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.inertiaEnabled = false
        view.autoenablesDefaultLighting = true
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.orthographicScale = Double(board.size) * 1.85
        camera.camera?.zFar = 100
        camera.position = SCNVector3(9, 8, 12)
        camera.look(at: SCNVector3Zero)
        view.scene?.rootNode.addChildNode(camera)
        view.pointOfView = camera
        view.defaultCameraController.target = SCNVector3Zero
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        view.addGestureRecognizer(tap)
        context.coordinator.update(view)
        return view
    }
    func updateUIView(_ view: SCNView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.update(view)
    }

    final class Coordinator: NSObject {
        var parent: ArrowCubeScene
        private var layout: [Int] = []
        private var size = 0
        private var seed: UInt64?
        private var nodes: [Int: SCNNode] = [:]
        private var materials: [Int: [SCNMaterial]] = [:]
        init(_ parent: ArrowCubeScene) { self.parent = parent }

        @objc func tap(_ gesture: UITapGestureRecognizer) {
            guard parent.active, gesture.state == .ended, let view = gesture.view as? SCNView else { return }
            let hits = view.hitTest(gesture.location(in: view), options: [SCNHitTestOption.searchMode: SCNHitTestSearchMode.closest.rawValue])
            guard let node = hits.first?.node, let name = node.name, let id = Int(name),
                  nodes[id] === node else { return }
            parent.onTap(id)
        }

        func update(_ view: SCNView) {
            let board = parent.board
            guard let root = view.scene?.rootNode else { return }
            if layout != board.directions || size != board.size || seed != board.seed {
                nodes.values.forEach { $0.removeFromParentNode() }
                nodes.removeAll()
                layout = board.directions; size = board.size; seed = board.seed
            }
            let remaining = Set(board.remaining)
            let removed = nodes.keys.filter { !remaining.contains($0) }
            for id in removed {
                guard let node = nodes.removeValue(forKey: id) else { continue }
                let d = ArrowCubeBoard.delta(board.directions[id])
                if parent.reducedMotion { node.removeFromParentNode() }
                else {
                    let action = SCNAction.moveBy(x: CGFloat(d.0 * (size + 2)), y: CGFloat(d.1 * (size + 2)), z: CGFloat(d.2 * (size + 2)), duration: 0.22)
                    node.name = nil
                    node.runAction(.sequence([.group([action, .fadeOut(duration: 0.22)]), .removeFromParentNode()]))
                }
            }
            let center = Float(size - 1) / 2
            for id in board.remaining where nodes[id] == nil {
                let c = board.coordinates(id)
                let box = SCNBox(width: 0.92, height: 0.92, length: 0.92, chamferRadius: 0.035)
                let direction = board.directions[id]
                if materials[direction] == nil { materials[direction] = Self.makeMaterials(direction) }
                box.materials = materials[direction] ?? []
                let node = SCNNode(geometry: box)
                node.name = String(id)
                node.position = SCNVector3(Float(c.0)-center, Float(c.1)-center, Float(c.2)-center)
                root.addChildNode(node)
                nodes[id] = node
            }
        }

        // SCNBox material order: front, right, back, left, top, bottom.
        // Project each world-axis arrow into the local face basis. A dot
        // means toward the viewer through this face; a cross means inward.
        private static func makeMaterials(_ direction: Int) -> [SCNMaterial] {
            let d = ArrowCubeBoard.delta(direction)
            let axes: [((Int,Int,Int),(Int,Int,Int),(Int,Int,Int))] = [
                ((1,0,0),(0,1,0),(0,0,1)), ((0,0,-1),(0,1,0),(1,0,0)),
                ((-1,0,0),(0,1,0),(0,0,-1)), ((0,0,1),(0,1,0),(-1,0,0)),
                ((1,0,0),(0,0,-1),(0,1,0)), ((1,0,0),(0,0,1),(0,-1,0))
            ]
            func dot(_ a: (Int,Int,Int), _ b: (Int,Int,Int)) -> Int { a.0*b.0+a.1*b.1+a.2*b.2 }
            return axes.map { basis in
                let x = dot(d,basis.0), y = dot(d,basis.1), normal = dot(d,basis.2)
                let glyph = normal == 1 ? "⊙" : normal == -1 ? "⊗" : x == 1 ? "→" : x == -1 ? "←" : y == 1 ? "↑" : "↓"
                let image = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128)).image { context in
                    let rect = CGRect(x: 0, y: 0, width: 128, height: 128)
                    UIColor(red: 0.96, green: 0.89, blue: 0.72, alpha: 1).setFill()
                    context.fill(rect)
                    UIColor(red: 0.71, green: 0.53, blue: 0.27, alpha: 1).setStroke()
                    let border = UIBezierPath(roundedRect: rect.insetBy(dx: 4, dy: 4), cornerRadius: 10)
                    border.lineWidth = 4; border.stroke()
                    let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 76, weight: .semibold), .foregroundColor: UIColor(red: 0.12, green: 0.25, blue: 0.29, alpha: 1)]
                    let text = glyph as NSString
                    let dimensions = text.size(withAttributes: attrs)
                    text.draw(at: CGPoint(x: (128-dimensions.width)/2, y: (128-dimensions.height)/2), withAttributes: attrs)
                }
                let material = SCNMaterial()
                material.diffuse.contents = image
                material.lightingModel = .lambert
                return material
            }
        }
    }
}

private struct ArrowCubePuzzle: View {
    let board: ArrowCubeBoard
    let game: GameID
    let active: Bool
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var blocked = false
    @State private var showList = false
    private func remove(_ id: Int) {
        guard active else { return }
        guard board.canRemove(id) else { blocked = true; model.feedback(for: game); return }
        blocked = false
        _ = model.editExpanded(game) { state in
            guard case .arrowCube(var b) = state, b.remove(id) else { return false }
            state = .arrowCube(b)
            return true
        }
    }
    var body: some View {
        VStack(spacing: 14) {
            Text(model.t("arrowcube.remaining", board.remaining.count, board.total))
                .font(.headline).monospacedDigit().accessibilityIdentifier("arrowcube.remaining")
            ProgressView(value: Double(board.moves), total: Double(board.total))
                .tint(GamePalette.tint(game))
            ArrowCubeScene(board: board, active: active, reducedMotion: reducedMotion, onTap: remove)
                .frame(height: 360)
                .background(GameBoardSurface(game: game, cornerRadius: 20))
                .accessibilityHidden(true)
            Text(model.t(blocked ? "arrowcube.blocked" : "arrowcube.controls"))
                .font(.subheadline).foregroundStyle(blocked ? Color.orange : Color.secondary)
                .multilineTextAlignment(.center)
            Text(model.t("arrowcube.legend")).font(.caption).foregroundStyle(.secondary)
            Button(model.t("arrowcube.list")) { showList = true }
                .buttonStyle(.bordered).disabled(!active)
                .sheet(isPresented: $showList) {
                    NavigationStack {
                        List(board.remaining, id: \.self) { id in
                            let c = board.coordinates(id)
                            Button {
                                remove(id); showList = false
                            } label: {
                                Text(model.t("arrowcube.piece", c.0+1, c.1+1, c.2+1, model.t("arrowcube.direction.\(board.directions[id])")))
                            }.disabled(!active).accessibilityIdentifier("arrowcube.piece.\(id)")
                        }.navigationTitle(model.t("arrowcube.list"))
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(model.t("arrowcube.close")) { showList = false } } }
                    }
                }
        }
    }
}
