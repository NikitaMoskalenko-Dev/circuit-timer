from pathlib import Path
import math, struct, wave, json
root = Path(__file__).resolve().parents[1] / 'Resources'
for name, frequency, duration in [('tick', 660, .09), ('transition', 880, .22), ('finish', 1100, .45)]:
    with wave.open(str(root / (name + '.wav')), 'wb') as out:
        out.setparams((1, 2, 22050, 0, 'NONE', 'not compressed'))
        frames = int(duration * 22050)
        out.writeframes(b''.join(struct.pack('<h', int(6500 * math.sin(2*math.pi*frequency*i/22050) * min(1,i/220,(frames-i)/440))) for i in range(frames)))
pairs = {
'Circuit Timer':'Circuit Timer', 'Background timer\nexperiment':'Проверка\nфонового таймера', 'Lock your iPhone after starting. Compare the current stage, sounds and Live Activity with the event log.':'После старта заблокируйте iPhone. Сравните этапы, звук и Live Activity с журналом событий.',
'Test sequence':'Сценарий', 'Quick · 2:03':'Быстрый · 2:03', 'Reference · 19:40':'Эталон · 19:40', 'Short intervals · 0:28':'Интервалы 1–3 с · 0:28', 'Long rest · 10:33':'Длинный отдых · 10:33',
'HealthKit experiment (iOS 26+)':'Эксперимент HealthKit (iOS 26+)', 'Requests workout permission only. No health data is read and no workout is saved.':'Только разрешение на тренировочную сессию. Медицинские данные не читаются, тренировка не сохраняется.',
'Baseline: no continuous background runtime. Suspension is expected; measure when it happens.':'Базовый режим без постоянного фонового выполнения. Ожидается приостановка процесса — измеряем, когда она произойдёт.',
'Sound signals':'Звуковые сигналы', 'Duck music during signals':'Приглушать музыку на время сигнала', 'Test sound':'Проверить звук', 'Signals mix with music and may play in Silent Mode. Device volume is unchanged.':'Сигналы звучат вместе с музыкой, в том числе в бесшумном режиме. Громкость устройства не меняется.',
'Start experiment':'Начать проверку', 'Starting…':'Запуск…', 'Preparation':'Подготовка', 'Work':'Работа', 'Rest':'Отдых', 'Between rounds':'Между кругами', 'Paused':'Пауза', 'Pause':'Пауза', 'Resume':'Продолжить', 'Stop':'Завершить', 'Stop workout':'Завершить тренировку', 'Stop this workout?':'Завершить тренировку?', 'Stay paused':'Оставить на паузе', 'Skip stage':'Пропустить этап', 'Completed':'Завершена', 'Stopped':'Остановлена', 'Finish':'Финиш', 'NEXT':'ДАЛЕЕ',
'Thrusters':'Трастеры с гирей', 'Kettlebell swings':'Махи гирей', 'Kettlebell press':'Жим гирей', 'Goblet squats':'Приседания с гирей', 'Get ready':'Приготовьтесь',
'Measurements':'Измерения', 'Largest transition delay':'Максимальная задержка', 'Runtime gaps > 2 seconds':'Пробелов выполнения > 2 с', 'Mark observation':'Отметить наблюдение', 'Export event log':'Экспорт журнала', 'Event log':'Журнал событий', 'Done':'Готово', 'Next: %@':'Далее: %@', 'Round %lld / %lld':'Круг %1$lld / %2$lld', 'Remaining %@':'Осталось %@',
'Live Activity requested':'Live Activity создана', 'Live Activities are disabled in Settings':'Live Activities отключены в настройках', 'Update delayed':'Обновление задерживается',
'API success does not confirm what appeared on the Lock Screen. Observe the card on the device.':'Успешный вызов API не доказывает обновление экрана. Проверяйте карточку на устройстве.',
'Interrupted. Restored checkpoint is approximate; unknown time was not counted.':'Тренировка прервана. Восстановлено приблизительное время последней записи. Неизвестный промежуток не учтён.',
'Workout sessions require iOS 26 or later.':'Для тренировочной сессии нужна iOS 26 или новее.', 'Workout permission was not granted.':'Разрешение на тренировочную сессию не предоставлено.',
'%lld seconds · %lld full rounds · %lld skipped work stages':'%1$lld сек · полных кругов: %2$lld · пропусков работы: %3$lld',
}
(root / 'Localizable.xcstrings').write_text(json.dumps({'sourceLanguage':'en','strings':{k:{'localizations':{'ru':{'stringUnit':{'state':'translated','value':v}}}} for k,v in pairs.items()},'version':'1.0'},ensure_ascii=False,indent=2)+'\n')
