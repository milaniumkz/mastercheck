const definitions = [
  ['furniture', 'Мебель и столярные работы', [
    ['assembly', 'Сборка мебели'], ['cabinet-furniture', 'Изготовление корпусной мебели'],
    ['upholstered-furniture', 'Изготовление мягкой мебели'], ['custom-kitchens', 'Кухни на заказ'],
    ['wardrobes', 'Шкафы и гардеробные на заказ'], ['furniture-installation', 'Монтаж встроенной мебели'],
    ['furniture-repair', 'Ремонт и реставрация мебели'], ['upholstery', 'Перетяжка мягкой мебели'],
    ['countertops', 'Установка столешниц'], ['carpentry', 'Столярные изделия и подгонка'],
  ]],
  ['plumbing', 'Сантехника и водоснабжение', [
    ['leaks', 'Устранение протечек'], ['faucets', 'Установка и ремонт смесителей'],
    ['toilets', 'Монтаж унитазов и инсталляций'], ['sinks', 'Установка раковин и моек'],
    ['showers', 'Монтаж ванн и душевых кабин'], ['water-pipes', 'Монтаж водопровода'],
    ['sewer-pipes', 'Монтаж канализации'], ['drain-cleaning', 'Устранение засоров'],
    ['water-heaters', 'Установка водонагревателей'], ['water-filters', 'Установка фильтров воды'],
    ['water-meters', 'Монтаж счётчиков воды'], ['pumps', 'Ремонт насосов и насосных станций'],
  ]],
  ['electrical', 'Электрика и освещение', [
    ['electrical-diagnostics', 'Диагностика электрики'], ['wiring', 'Монтаж и замена проводки'],
    ['sockets', 'Розетки и выключатели'], ['lighting', 'Светильники и люстры'],
    ['distribution-board', 'Электрощиты и автоматы'], ['grounding', 'Заземление и защита'],
    ['appliance-connection', 'Подключение электроприборов'], ['outdoor-lighting', 'Уличное освещение'],
    ['electric-floor-heating', 'Электрический тёплый пол'], ['backup-power', 'Резервное электропитание'],
  ]],
  ['tiling', 'Плиточные работы', [
    ['wall-tiles', 'Укладка настенной плитки'], ['floor-tiles', 'Укладка напольной плитки'],
    ['porcelain-tiles', 'Монтаж керамогранита'], ['mosaic', 'Укладка мозаики'],
    ['kitchen-backsplash', 'Кухонный фартук'], ['grouting', 'Затирка и герметизация швов'],
    ['tile-repair', 'Замена и ремонт плитки'], ['tile-waterproofing', 'Гидроизоляция под плитку'],
  ]],
  ['masonry', 'Кладка, камень и бетон', [
    ['brickwork', 'Кирпичная кладка'], ['blockwork', 'Кладка газоблоков и пеноблоков'],
    ['stonework', 'Кладка и облицовка камнем'], ['concrete', 'Бетонные работы'],
    ['foundation', 'Устройство и ремонт фундаментов'], ['masonry-repair', 'Ремонт кирпичных стен'],
    ['screed', 'Стяжка пола'], ['paving', 'Укладка тротуарной плитки'],
  ]],
  ['finishing', 'Отделка стен и потолков', [
    ['plastering', 'Штукатурка'], ['putty', 'Шпаклёвка и подготовка поверхностей'],
    ['painting', 'Покраска стен и потолков'], ['wallpaper', 'Поклейка обоев'],
    ['decorative-plaster', 'Декоративная штукатурка'], ['drywall', 'Монтаж гипсокартона'],
    ['suspended-ceilings', 'Подвесные потолки'], ['stretch-ceilings', 'Натяжные потолки'],
    ['interior-panels', 'Монтаж стеновых панелей'],
  ]],
  ['flooring', 'Напольные покрытия', [
    ['laminate', 'Укладка ламината'], ['parquet', 'Укладка паркета и инженерной доски'],
    ['parquet-restoration', 'Циклёвка и реставрация паркета'], ['linoleum', 'Укладка линолеума'],
    ['vinyl', 'Укладка кварцвинила и ПВХ-плитки'], ['carpet', 'Укладка ковролина'],
    ['baseboards', 'Монтаж плинтусов и порогов'], ['leveling-floor', 'Выравнивание основания пола'],
  ]],
  ['openings', 'Окна, двери и остекление', [
    ['interior-doors', 'Монтаж межкомнатных дверей'], ['entry-doors', 'Монтаж входных дверей'],
    ['locks', 'Замена замков и дверной фурнитуры'], ['windows', 'Монтаж окон'],
    ['window-repair', 'Регулировка и ремонт окон'], ['glass-replacement', 'Замена стеклопакетов'],
    ['mosquito-screens', 'Изготовление и установка москитных сеток'],
    ['balcony-glazing', 'Остекление балконов и лоджий'],
  ]],
  ['heating', 'Отопление, вентиляция и кондиционеры', [
    ['radiators', 'Монтаж и замена радиаторов'], ['heating-pipes', 'Монтаж труб отопления'],
    ['hydronic-floor-heating', 'Водяной тёплый пол'], ['heating-service', 'Промывка и диагностика отопления'],
    ['boiler-service', 'Монтаж и обслуживание котельного оборудования'],
    ['air-conditioning-installation', 'Монтаж кондиционеров'], ['air-conditioning-service', 'Обслуживание кондиционеров'],
    ['ventilation-installation', 'Монтаж вентиляции'], ['duct-cleaning', 'Чистка вентиляции'],
  ]],
  ['exterior', 'Кровля, фасады и утепление', [
    ['roof-installation', 'Монтаж кровли'], ['roof-repair', 'Ремонт кровли'],
    ['gutters', 'Монтаж и ремонт водостоков'], ['facade-cladding', 'Облицовка фасадов'],
    ['facade-painting', 'Покраска фасадов'], ['facade-insulation', 'Утепление фасадов'],
    ['attic-insulation', 'Утепление чердаков и перекрытий'], ['external-waterproofing', 'Наружная гидроизоляция'],
  ]],
  ['construction', 'Строительство и комплексный ремонт', [
    ['renovation', 'Комплексный ремонт жилья'], ['bathroom-renovation', 'Ремонт санузла под ключ'],
    ['kitchen-renovation', 'Ремонт кухни'], ['demolition', 'Демонтаж и разборка'],
    ['partitions', 'Монтаж перегородок'], ['frame-structures', 'Каркасные конструкции'],
    ['stairs', 'Изготовление и монтаж лестниц'], ['soundproofing', 'Звукоизоляция'],
    ['estimation', 'Обмеры и составление сметы'],
  ]],
  ['metal', 'Металлоконструкции и сварка', [
    ['welding', 'Сварочные работы'], ['metal-fabrication', 'Изготовление металлоконструкций'],
    ['fences', 'Монтаж заборов'], ['gates', 'Монтаж и ремонт ворот'],
    ['canopies', 'Изготовление навесов'], ['railings', 'Монтаж перил и ограждений'],
  ]],
  ['handyman', 'Мастер на час', [
    ['small-repairs', 'Мелкий бытовой ремонт'], ['wall-mounting', 'Навеска полок, карнизов и зеркал'],
    ['tv-mounting', 'Монтаж кронштейна для телевизора'], ['blinds', 'Установка жалюзи и рулонных штор'],
    ['furniture-hardware', 'Замена ручек, петель и направляющих'], ['sealing', 'Герметизация бытовых стыков'],
  ]],
  ['appliances', 'Ремонт бытовой техники', [
    ['washing-machines', 'Стиральные машины'], ['dishwashers', 'Посудомоечные машины'],
    ['refrigerators', 'Холодильники и морозильники'], ['cookers', 'Плиты, духовки и варочные панели'],
    ['cooktop-hoods', 'Кухонные вытяжки'], ['vacuum-cleaners', 'Пылесосы и роботы-пылесосы'],
    ['small-appliances', 'Мелкая бытовая техника'],
  ]],
  ['low-voltage', 'Связь, безопасность и умный дом', [
    ['network-cabling', 'Прокладка интернет-кабеля'], ['wifi', 'Настройка Wi-Fi и домашних сетей'],
    ['intercoms', 'Установка домофонов'], ['cctv', 'Монтаж видеонаблюдения'],
    ['alarms', 'Монтаж сигнализации'], ['smart-home', 'Монтаж и настройка умного дома'],
    ['access-control', 'Системы контроля доступа'], ['antenna', 'Монтаж антенн и ТВ-кабеля'],
  ]],
  ['cleaning', 'Клининг и химчистка', [
    ['regular-cleaning', 'Поддерживающая уборка'], ['deep-cleaning', 'Генеральная уборка'],
    ['post-construction-cleaning', 'Уборка после ремонта'], ['window-cleaning', 'Мойка окон и витрин'],
    ['sofa-cleaning', 'Химчистка мягкой мебели'], ['carpet-cleaning', 'Химчистка ковров'],
    ['office-cleaning', 'Уборка офисов'], ['specialty-cleaning', 'Дезинфекция и специальная уборка'],
  ]],
  ['landscaping', 'Участок, сад и благоустройство', [
    ['landscape-work', 'Благоустройство участка'], ['lawn', 'Устройство и стрижка газона'],
    ['trees', 'Обрезка и уход за деревьями'], ['planting', 'Посадка растений'],
    ['irrigation', 'Монтаж систем полива'], ['drainage', 'Дренаж участка'],
    ['snow-clearing', 'Уборка снега'], ['greenhouses', 'Сборка и монтаж теплиц'],
  ]],
  ['moving', 'Переезды и грузовые услуги', [
    ['apartment-moving', 'Квартирные переезды'], ['office-moving', 'Офисные переезды'],
    ['loaders', 'Услуги грузчиков'], ['packing', 'Упаковка вещей и мебели'],
    ['furniture-delivery', 'Доставка мебели и техники'], ['debris-removal', 'Вывоз строительного мусора'],
  ]],
  ['design', 'Проектирование и техническая помощь', [
    ['interior-design', 'Дизайн интерьера'], ['layout-drawings', 'Планы и рабочие чертежи'],
    ['furniture-design', 'Проектирование мебели'], ['three-d-visualization', '3D-визуализация'],
    ['technical-supervision', 'Технический надзор'], ['property-handover', 'Приёмка помещений'],
  ]],
];

const searchTerms = {
  furniture: 'мебельщики мебельщик столяр сборщик',
  plumbing: 'сантехники сантехник водопроводчик',
  electrical: 'электрики электрик электромонтажник',
  tiling: 'плиточники плиточник облицовщик',
  masonry: 'каменщики каменщик бетонщик',
  finishing: 'отделочники маляр штукатур',
  exterior: 'кровельщик фасадчик',
  metal: 'сварщики сварщик',
  cleaning: 'клининг уборщики химчистка',
};

export const groups = definitions.map(([id, name, services]) => ({
  id, name, searchTerms: searchTerms[id] ?? '', services: services.map(([serviceId, serviceName]) => ({ id: serviceId, name: serviceName })),
}));

const services = new Map(groups.flatMap((group) =>
  group.services.map((service) => [service.id, { ...service, groupId: group.id, groupName: group.name }])));
export const findService = (id) => services.get(id);
