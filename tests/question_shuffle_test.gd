extends Node

var failures: Array[String] = []

func _ready() -> void:
    call_deferred("_run_test")

func _check(condition: bool, message: String) -> void:
    if not condition:
        failures.append(message)
        push_error(message)

func _settle() -> void:
    for _i in range(3):
        await get_tree().process_frame

func _check_shuffle(question: Dictionary, expected_options: Array, correct_answer: String, context: String) -> void:
    var options: Array = question["options"]
    var sorted_options := options.duplicate()
    var expected_sorted := expected_options.duplicate()
    sorted_options.sort()
    expected_sorted.sort()
    _check(sorted_options == expected_sorted, context + ": conjunto de alternativas alterado")
    var correct_index: int = int(question["correct_index"])
    var valid_index := correct_index >= 0 and correct_index < options.size()
    _check(valid_index, context + ": indice fora dos limites")
    if valid_index:
        _check(str(options[correct_index]) == correct_answer, context + ": resposta correta perdida")

func _test_shuffle() -> void:
    for initial_index in range(3):
        for _iteration in range(32):
            var question := {
                "options": ["A", "B", "C"],
                "correct_index": initial_index,
            }
            var original: Array = question["options"].duplicate()
            var answer: String = original[initial_index]
            QuestionBank.shuffle_options(question)
            _check_shuffle(question, original, answer, "shuffle inicial")
            for _retry in range(3):
                var previous_index: int = int(question["correct_index"])
                QuestionBank.shuffle_options(question, true)
                _check_shuffle(question, original, answer, "shuffle apos erro")
                _check(int(question["correct_index"]) != previous_index, "Resposta correta repetiu a posicao")

func _test_menu() -> void:
    var menu = preload("res://ui/main_menu.tscn").instantiate()
    add_child(menu)
    menu._show_instructions()
    await _settle()
    var panel: Panel = menu.instructions_panel
    var body: Label = panel.get_node("InstructionsBody")
    var button: Button = panel.get_node("InstructionsCloseButton")
    _check(body.get_rect().end.y <= button.position.y, "Texto do menu sobrepoe ENTENDI")
    _check(button.get_rect().end.y <= panel.size.y, "ENTENDI fora do painel")
    _check(body.size.y >= body.get_combined_minimum_size().y, "Texto do menu cortado")
    menu._close_instructions()
    await _settle()
    _check(menu.instructions_panel == null, "Painel de instrucoes nao fechou")
    menu.free()

func _check_hud(hud, context: String) -> void:
    var phase_title: Label = hud.phase_label
    var progress: Label = hud.progress_label
    var question: Label = hud.question_label
    var instructions: Label = hud.instructions_label
    var panel: Control = instructions.get_parent() as Control
    _check(phase_title.get_rect().end.y <= progress.position.y, context + ": titulo sobrepoe progresso")
    _check(progress.get_rect().end.x <= question.position.x, context + ": progresso sobrepoe pergunta")
    _check(question.get_rect().end.x <= hud.score_label.position.x, context + ": pergunta sobrepoe pontos")
    _check(progress.get_rect().end.y <= instructions.position.y, context + ": progresso sobrepoe instrucoes")
    _check(instructions.get_rect().end.y <= panel.size.y, context + ": instrucoes fora do HUD")
    _check(phase_title.size.y >= phase_title.get_combined_minimum_size().y, context + ": titulo cortado")
    _check(instructions.size.y >= instructions.get_combined_minimum_size().y, context + ": instrucoes cortadas")

func _check_visible_options(phase, phase_id: String, expected: Array) -> void:
    for i in range(expected.size()):
        var visible_answer: String
        match phase_id:
            "frog":
                visible_answer = phase.pads[i].answer_label.text
            "bird":
                visible_answer = phase.gate.option_labels[i].text
            "worm":
                visible_answer = phase.fruits[i].answer_label.text
        _check(visible_answer == str(expected[i]), phase_id + ": alternativa exibida difere da alternativa validada")

func _test_phase(scene: PackedScene, phase_id: String) -> void:
    GameState.reset_game()
    var phase = scene.instantiate()
    add_child(phase)
    # Impede que a barreira ou a entrada fisica submetam respostas durante o teste.
    phase.set_process(false)
    if phase_id == "worm":
        phase.player.set_physics_process(false)
    await _settle()
    _check_hud(phase.hud, phase_id)
    var question: Dictionary = phase.questions[0]
    var initial_options: Array = question["options"].duplicate()
    var initial_index: int = int(question["correct_index"])
    var correct_answer: String = initial_options[initial_index]
    var question_id: String = str(question["id"])
    var question_text: String = str(question["question"])
    var initial_explanation: String = str(question["explanation"])
    _check_visible_options(phase, phase_id, initial_options)

    # Executa a mesma rotina assincrona acionada durante o jogo real.
    await phase._submit_answer((initial_index + 1) % initial_options.size())
    await _settle()
    var retry: Dictionary = phase.questions[0]
    _check(phase.question_index == 0, phase_id + ": erro avancou o desafio")
    _check(str(retry["id"]) == question_id and str(retry["question"]) == question_text, phase_id + ": pergunta mudou apos erro")
    _check(str(retry["explanation"]) == initial_explanation, phase_id + ": explicacao mudou apos erro")
    _check(phase.hud.question_label.text == question_text and phase.hud.progress_label.text == "Desafio 1/3", phase_id + ": HUD avancou apos erro")
    _check(GameState.score == 0 and GameState.wrong_answers == 1 and GameState.correct_answers == 0, phase_id + ": pontuacao incorreta apos erro")
    _check_shuffle(retry, initial_options, correct_answer, phase_id)
    _check(int(retry["correct_index"]) != initial_index, phase_id + ": resposta correta nao mudou de posicao")
    _check_visible_options(phase, phase_id, retry["options"])
    var retry_index: int = int(retry["correct_index"])
    if retry_index >= 0 and retry_index < initial_options.size():
        await phase._submit_answer(retry_index)
        await _settle()
        _check(phase.question_index == 1, phase_id + ": acerto nao avancou a pergunta")
        _check(GameState.score == 10 and GameState.correct_answers == 1 and GameState.wrong_answers == 1, phase_id + ": pontuacao incorreta apos acerto")
    phase.free()
    await _settle()

func _run_test() -> void:
    AudioManager.set_sfx_enabled(false)
    await _settle()
    _test_shuffle()
    await _test_menu()
    await _test_phase(preload("res://minigames/frog/frog_minigame.tscn"), "frog")
    await _test_phase(preload("res://minigames/bird/bird_minigame.tscn"), "bird")
    await _test_phase(preload("res://minigames/worm/worm_minigame.tscn"), "worm")
    AudioManager.stop_all_sfx()
    await _settle()
    _check(AudioManager.active_sfx_count() == 0, "Audio ainda ativo apos teardown")
    if failures.is_empty():
        print("ZOOQUEST_QUESTION_SHUFFLE_TEST=PASS")
        print("ZOOQUEST_QUESTION_SHUFFLE_TEARDOWN=PASS")
        get_tree().call_deferred("quit", 0)
    else:
        print("ZOOQUEST_QUESTION_SHUFFLE_TEST=FAIL")
        print("FAILURES=" + str(failures.size()))
        get_tree().call_deferred("quit", 1)
