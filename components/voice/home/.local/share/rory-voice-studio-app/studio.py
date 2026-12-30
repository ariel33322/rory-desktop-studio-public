#!/usr/bin/python3
import sys, json, math, time, wave, array, tempfile, os
from pathlib import Path
from PySide6.QtWidgets import *
from PySide6.QtGui import *
from PySide6.QtCore import *
from profiles import DATA,DORA,ROOT,ORIGINAL,VOICES,LANGS,STYLES,RANGES,Library,valid,read,write,preset
import rory

BASE=Path(__file__).resolve().parent
FULL=True
ICON=BASE/'studio.svg'
def label(text,kind='',wrap=False):
    w=QLabel(text);w.setTextFormat(Qt.PlainText);w.setObjectName(kind);w.setWordWrap(wrap);return w
def btn(text,slot=None,kind=''):
    b=QPushButton(text);b.setObjectName(kind);b.setCursor(Qt.PointingHandCursor)
    if slot:b.clicked.connect(lambda checked=False:slot())
    return b
def row(*parts):
    l=QHBoxLayout();l.setSpacing(9)
    for p in parts:
        if isinstance(p,int): l.addStretch(p)
        else:l.addWidget(p)
    return l
def card(kind='card'):
    w=QFrame();w.setObjectName(kind);l=QVBoxLayout(w);l.setContentsMargins(18,16,18,16);l.setSpacing(12);return w,l
def combo():
    w=QComboBox();w.setSizeAdjustPolicy(QComboBox.AdjustToMinimumContentsLengthWithIcon)
    w.setSizePolicy(QSizePolicy.Expanding,QSizePolicy.Fixed);w.setMinimumContentsLength(6);return w
def voice_name(code):return code[3:].replace('_',' ').title()
def profile_key(p,text):return (text,tuple(sorted(p.items())))
def savewav(path,pcm):
    with wave.open(str(path),'wb') as f:
        f.setparams((1,2,24000,0,'NONE',''));f.writeframes(pcm)

class Wave(QWidget):
    def __init__(self,art=False):
        super().__init__(); self.art=art;self.peaks=[];self.pos=0
        self.setMinimumHeight(66 if art else 106)
        if art:self.setFixedWidth(112)
    def setpcm(self,pcm):
        a=array.array('h',pcm); step=max(1,len(a)//650)
        self.peaks=[max(map(abs,a[i:i+step])) for i in range(0,len(a),step)]
        self.pos=0;self.update()
    def paintEvent(self,event):
        p=QPainter(self);p.setRenderHint(QPainter.Antialiasing)
        w,h=self.width(),self.height()
        if not self.art:
            p.setPen(Qt.NoPen);p.setBrush(QColor('#12121f'));p.drawRoundedRect(self.rect(),12,12)
            for i in range(1,10):
                p.setPen(QColor('#262338'));p.drawLine(i*w//10,9,i*w//10,h-9)
        if self.art or not self.peaks:
            for j in range(11):
                poly=QPolygonF()
                for x in range(w):
                    u=x/w
                    y=math.sin(u*11+j*.25)*math.sin(u*math.pi)**2
                    poly.append(QPointF(x,h*(.5+y*.37+(j-5)*.016)))
                p.setPen(QPen(QColor.fromHsv(252+j*4,134,244,185 if self.art else 115),1.4));p.drawPolyline(poly)
            return
        n=max(1,w//4);scale=max(1,max(self.peaks))
        for i in range(n):
            a=i*len(self.peaks)//n;b=(i+1)*len(self.peaks)//n
            v=max(1,max(self.peaks[a:max(a+1,b)])/scale*(h*.4))
            p.setPen(QPen(QColor('#f8d9ff' if i/n<self.pos else '#a17afa'),2.4,Qt.SolidLine,Qt.RoundCap))
            p.drawLine(QPointF(i*4+2,h/2-v),QPointF(i*4+2,h/2+v))

class Studio(QMainWindow):
    def __init__(self):
        super().__init__()
        self.setWindowTitle('Rory Voice Studio');self.setWindowIcon(QIcon(str(ICON)))
        self.resize(1260,910);self.setMinimumSize(570,500)
        self.lib=Library();self.profile=ORIGINAL;self.style='Neutral';self.loading=True
        self.pcm=b'';self.cache={};self.proc=None;self.player=None;self.busy=False
        self.temp=tempfile.TemporaryDirectory(prefix='rory-audio-')
        self.options=DATA/'options.json';self.opts=read(self.options) if self.options.exists() else {}
        body=QWidget();body.setObjectName('root');self.setCentralWidget(body)
        base=QHBoxLayout(body);base.setContentsMargins(0,0,0,0);base.setSpacing(0)
        self.rail=QFrame();self.rail.setObjectName('rail')
        l=QVBoxLayout(self.rail);l.setContentsMargins(14,24,14,18);l.setSpacing(9)
        logo=QLabel();logo.setPixmap(QIcon(str(ICON)).pixmap(44,44))
        self.brand=label('Rory\nVoice Studio','head');l.addLayout(row(logo,self.brand,1));l.addSpacing(24)
        self.stack=QStackedWidget();self.nav=[]
        for i,(ico,title) in enumerate(zip(['◉','◈','▤','▷','⚙'],['Voz','Perfiles','Biblioteca','Pruebas','Ajustes'])):
            b=btn(ico+'   '+title,lambda i=i:self.page(i),'nav')
            b.setCheckable(True);b.setToolTip(title);b.setAccessibleName(title);self.nav.append(b);l.addWidget(b)
        l.addStretch();self.local=label('●   Kokoro local','green');l.addWidget(self.local)
        self.sub=label('CPU   /   24 kHz','muted');l.addWidget(self.sub)
        base.addWidget(self.rail);base.addWidget(self.stack,1)
        self.pages=[]
        for name in ['Editor de voz','Perfiles','Biblioteca de voces','Pruebas de voz','Ajustes']:
            area=QScrollArea();area.setWidgetResizable(True);area.setFrameShape(QFrame.NoFrame)
            w=QWidget();area.setWidget(w);p=QVBoxLayout(w);p.setContentsMargins(20,18,20,18);p.setSpacing(14)
            self.pages.append(p);self.stack.addWidget(area)
            if name!='Editor de voz':p.addWidget(label(name,'title'))
        self.editor();self.profiles();self.library();self.tests();self.settings()
        self.clock=QTimer(self);self.clock.timeout.connect(self.tick);self.clock.start(65)
        self.refresh();self.load(ORIGINAL);self.page(0)
    def page(self,n):
        self.stack.setCurrentIndex(n)
        for i,b in enumerate(self.nav):b.setChecked(i==n)
        if n==1:self.refresh()
        if n==4:self.backups()
    def editor(self):
        p=self.pages[0]
        self.title=label('Editor de voz','title')
        self.savebutton=btn('Guardar perfil',self.save)
        self.applybutton=btn('Aplicar a Rory',self.apply,'primary')
        self.top=row(self.title,1,self.savebutton,self.applybutton);p.addLayout(self.top)
        self.columns=QBoxLayout(QBoxLayout.LeftToRight);self.columns.setSpacing(15);p.addLayout(self.columns)
        left=QVBoxLayout();right=QVBoxLayout()
        for x in [left,right]: x.setSpacing(13)
        self.columns.addLayout(left,10);self.columns.addLayout(right,11)
        hero,l=card('hero');left.addWidget(hero)
        self.name=label('Dora','title');self.desc=label('','muted')
        info=QVBoxLayout();info.addWidget(label('VOZ SELECCIONADA','tiny'));info.addWidget(self.name);info.addWidget(self.desc)
        line=QHBoxLayout();line.addLayout(info,1);line.addWidget(Wave(True));l.addLayout(line)
        self.lang=combo();self.lang.addItems(LANGS);self.voice=combo()
        self.lang.setMinimumWidth(214);self.lang.currentTextChanged.connect(self.voices);self.voice.currentIndexChanged.connect(self.changed)
        self.voices(self.lang.currentText());l.addLayout(row(self.lang,self.voice))
        self.lang.setAccessibleName('Idioma');self.voice.setAccessibleName('Voz')
        box,l=card();left.addWidget(box);l.addLayout(row(label('Carácter','head'),1,btn('Restaurar Dora',lambda:self.load(ORIGINAL))))
        self.controls={};self.sliders={}
        for k,title,suffix,dec in [('speed','Velocidad',' ×',2),('pitch','Tono',' st',1),('volume','Volumen',' %',0),('sentence','Fin de frase',' ms',0),('clause','Comas',' ms',0)]:
            if k=='sentence':
                self.advanced=btn('Pausas y normalización   ▾');self.advanced.setCheckable(True);l.addWidget(self.advanced)
                extra=QWidget();l.addWidget(extra);extra.hide();self.advanced.toggled.connect(extra.setVisible)
                l=QVBoxLayout(extra);l.setContentsMargins(0,0,0,0)
            lo,hi=RANGES[k];factor=10**dec
            s=QSlider(Qt.Horizontal);s.setRange(round(lo*factor),round(hi*factor))
            v=QDoubleSpinBox();v.setDecimals(dec);v.setRange(lo,hi);v.setSuffix(suffix);v.setSingleStep(1/factor if dec else (10 if k!='volume' else 1))
            v.setButtonSymbols(QAbstractSpinBox.NoButtons);v.setFixedWidth(90);v.setAlignment(Qt.AlignCenter)
            v.setKeyboardTracking(False);s.setAccessibleName(title);v.setAccessibleName(title)
            self.controls[k]=v;self.sliders[k]=s
            s.valueChanged.connect(lambda n,v=v,f=factor:v.setValue(n/f))
            v.valueChanged.connect(lambda n,s=s,f=factor:s.setValue(round(n*f)))
            v.valueChanged.connect(self.manual)
            t=label(title);t.setMinimumWidth(87);l.addLayout(row(t,s,v))
        self.norm=QCheckBox('Normalizar picos antes del volumen');l.addWidget(self.norm);self.norm.toggled.connect(self.changed)
        l.addWidget(label('Tono en semitonos (st). Las pausas dependen de la puntuación y del ritmo natural.','muted',True))
        box,l=card();left.addWidget(box);l.addWidget(label('Estilo de habla','head'))
        self.styles={};grid=QGridLayout();grid.setSpacing(7);l.addLayout(grid)
        for i,name in enumerate(STYLES):
            b=btn(name,lambda n=name:self.choose(n),'style');b.setCheckable(True)
            grid.addWidget(b,i//3,i%3);self.styles[name]=b
            speed,pitch,volume,end,comma=STYLES[name]
            b.setToolTip(f'{speed:.2f}×   ·   {pitch:+.1f} st   ·   {volume}%   ·   {end} / {comma} ms')
        self.hint=label('','muted',True);l.addWidget(self.hint);left.addStretch()
        box,l=card();right.addWidget(box)
        self.counter=label('','muted');l.addLayout(row(label('Texto de prueba','head'),1,self.counter))
        self.text=QTextEdit();self.text.setAcceptRichText(False);self.text.setMinimumHeight(100);self.text.setMaximumHeight(170)
        self.text.setPlainText('Hola, soy Rory. ¿Qué te gustaría hacer hoy?')
        self.text.textChanged.connect(self.changed);l.addWidget(self.text,1)
        self.generate=btn('✦   Generar audio',self.render,'primary');l.addWidget(self.generate)
        self.progress=QProgressBar();self.progress.setRange(0,0);self.progress.setFixedHeight(4);self.progress.hide();l.addWidget(self.progress)
        box,l=card();right.addWidget(box)
        self.duration=label('—','muted');l.addLayout(row(label('Vista previa','head'),1,self.duration))
        self.wave=Wave();l.addWidget(self.wave)
        self.playbutton=btn('▶  Reproducir',self.play);self.stopbutton=btn('■  Detener',self.stop)
        self.wav=btn('Guardar WAV',self.wavsave)
        l.addLayout(row(self.playbutton,self.stopbutton,self.wav))
        self.status=label('','muted',True);l.addWidget(self.status)
        l.addWidget(label('COMPARAR LA MISMA FRASE','tiny'))
        self.a=btn('A   ·   Dora original',lambda:self.render(True,True))
        self.b=btn('B   ·   Mi versión',lambda:self.render(False,True))
        l.addLayout(row(self.a,self.b))
        box,l=card();right.addWidget(box);self.current=label('','head',True)
        l.addLayout(row(label('PERFIL EN EDICIÓN','tiny'),1,btn('Mis perfiles',lambda:self.page(1))))
        l.addWidget(self.current)
        self.route=label('','muted',True);l.addWidget(self.route);right.addStretch()
        p.addStretch()
    def resizeEvent(self,event):
        super().resizeEvent(event)
        if not hasattr(self,'columns'):return
        mini=self.width()<1100
        self.rail.setFixedWidth(78 if mini else 190)
        for w in (self.brand,self.sub,self.local):w.setVisible(not mini)
        for b in self.nav:b.setText(b.text()[0]+('' if mini else '   '+b.toolTip()))
        self.columns.setDirection(QBoxLayout.TopToBottom if self.width()<980 else QBoxLayout.LeftToRight)
        self.title.setVisible(self.width()>=740)
    def voices(self,language):
        self.voice.clear()
        for v,lang in VOICES.items():
            if lang==LANGS[language][1]:self.voice.addItem(voice_name(v),v)
    def values(self):
        return valid(dict(version=1,voice=self.voice.currentData(),style=self.style,normalize=self.norm.isChecked(),**{k:v.value() for k,v in self.controls.items()}))
    def load(self,name):
        p=DORA if name==ORIGINAL else self.lib.entries[name]
        self.loading=True;self.profile=name;self.style=p['style']
        self.lang.setCurrentText(next(k for k,v in LANGS.items() if v[1]==VOICES[p['voice']]))
        self.voice.setCurrentIndex(self.voice.findData(p['voice']))
        for k,v in self.controls.items():v.setValue(p[k])
        self.norm.setChecked(p['normalize']);self.loading=False;self.changed()
    def manual(self):
        if not self.loading:self.style='Personalizado';self.changed()
    def choose(self,name):
        self.loading=True
        for k,v in preset(name).items():self.controls[k].setValue(v)
        self.loading=False;self.style=name;self.changed()
    def changed(self):
        if self.loading or self.voice.currentIndex()<0:return
        p=self.values();self.name.setText(self.voice.currentText())
        self.desc.setText('Kokoro   /   '+self.lang.currentText())
        self.current.setText(self.profile+('   •   Editado' if p!=self.lib.entries.get(self.profile,DORA) else ''))
        self.counter.setText(str(len(self.text.toPlainText()))+' / 4000')
        self.hint.setText('Aproximación de voz suave. No produce un susurro real.' if self.style=='Susurro' else 'Recetas de ritmo, tono y volumen. Kokoro no interpreta emociones directamente.')
        for n,b in self.styles.items():b.setChecked(n==self.style)
        native=p['voice']=='ef_dora' and not p['normalize'] and not p['pitch'] and p['sentence']==250 and p['clause']==100
        self.applybutton.setEnabled(FULL or p['voice']=='ef_dora')
        self.route.setText('Aplicación local con efectos. Puedes revertirla en Ajustes.' if FULL else
            'Lista para aplicar en Rory. Puedes revertirla en Ajustes.' if native else
            'Rory solo recibe velocidad y volumen. Los efectos se conservan en Studio y WAV.' if p['voice']=='ef_dora' else
            'Esta voz está disponible en Studio y WAV. Rory solo admite Dora en español.')
        if self.player:self.stopplayer()
        if not self.busy:self.display()
    def profiles(self):
        p=self.pages[1];p.addWidget(label('El original está protegido. Selecciona un perfil y ábrelo para editarlo o aplicarlo.','muted',True))
        self.list=QListWidget();self.list.setMinimumHeight(210);p.addWidget(self.list,1)
        self.list.itemDoubleClicked.connect(lambda _:self.openprofile())
        p.addLayout(row(btn('Abrir',self.openprofile,'primary'),btn('Duplicar',lambda:self.nameit(False)),btn('Renombrar',lambda:self.nameit(True)),btn('Eliminar',self.delete)))
        p.addLayout(row(btn('Importar JSON',self.importfile),btn('Exportar JSON',self.exportfile),1))
    def refresh(self):
        self.list.clear()
        for n,v in {ORIGINAL:DORA,**self.lib.entries}.items():
            it=QListWidgetItem(f"{n}    ·    {voice_name(v['voice'])}    ·    {v['style']}    ·    {v['speed']:.2f}×")
            it.setData(Qt.UserRole,n);it.setToolTip(it.text());self.list.addItem(it)
            if n==self.profile:self.list.setCurrentItem(it)
    def selected(self):return self.list.currentItem().data(Qt.UserRole)
    def openprofile(self):self.load(self.selected());self.page(0)
    def save(self):
        n=self.profile if self.profile!=ORIGINAL else self.voice.currentText()+' · '+self.style
        self.askname(self.values(),n,self.profile if self.profile!=ORIGINAL else None)
    def askname(self,p,default,replace=None):
        n,ok=QInputDialog.getText(self,'Guardar perfil','Nombre del perfil',text=default)
        if not ok:return
        if replace and n.strip()==replace:
            if QMessageBox.question(self,'Actualizar','¿Actualizar el perfil guardado?')!=QMessageBox.Yes:return
        elif self.stack.currentIndex()==0:replace=None
        try:
            self.lib.save(n,p,replace);self.load(n.strip());self.refresh()
        except Exception as e:self.alert(e)
    def nameit(self,rename):
        n=self.selected()
        if rename and n==ORIGINAL:return self.alert('El perfil original está protegido.')
        self.askname(self.lib.entries.get(n,DORA),n if rename else n+' · copia',n if rename else None)
    def delete(self):
        n=self.selected()
        if n==ORIGINAL:return self.alert('Dora original siempre está disponible.')
        if QMessageBox.question(self,'Eliminar perfil','¿Eliminar «'+n+'» de Studio? La voz activa de Rory se conserva.')==QMessageBox.Yes:
            self.lib.delete(n)
            if n==self.profile:self.load(ORIGINAL)
            self.refresh()
    def importfile(self):
        f=QFileDialog.getOpenFileName(self,'Importar perfil','','JSON (*.json)')[0]
        if not f:return
        try:
            d=read(Path(f));self.askname(valid(d['profile']),d['name'])
        except Exception as e:self.alert(e)
    def exportfile(self):
        n=self.selected()
        f=QFileDialog.getSaveFileName(self,'Exportar perfil','voz-rory.json','JSON (*.json)')[0]
        if f:
            try:write(f,dict(name=n,profile=self.lib.entries.get(n,DORA)))
            except Exception as e:self.alert(e)
    def library(self):
        p=self.pages[2]
        p.addWidget(label('Voces locales agrupadas por pronunciación. Abre una para probarla con los controles actuales.','muted',True))
        self.catalog=QListWidget();p.addWidget(self.catalog,1)
        for title,(_,lang) in LANGS.items():
            for v,code in VOICES.items():
                if lang==code:
                    it=QListWidgetItem(f'{voice_name(v)}     /     {title}     ·     {v}')
                    it.setData(Qt.UserRole,(title,v));self.catalog.addItem(it)
        self.catalog.setCurrentRow(0)
        def select():
            title,v=self.catalog.currentItem().data(Qt.UserRole);self.lang.setCurrentText(title)
            self.voice.setCurrentIndex(self.voice.findData(v));self.page(0)
        self.catalog.itemDoubleClicked.connect(lambda _:select())
        p.addLayout(row(label(f'{len(VOICES)} voces instaladas','green'),1,btn('Usar en el editor',select,'primary')))
    def tests(self):
        p=self.pages[3];p.addWidget(label('Elige una frase o escribe la tuya en Voz. A reproduce Dora original y B tu versión con el mismo texto.','muted',True))
        for title,text in [('Conversación','Hola, soy Rory. ¿Qué te gustaría hacer hoy?'),('Pausas','Respira, tómate un momento. Cuando quieras, seguimos.'),('Pregunta','¿Y si probamos algo nuevo esta tarde?'),('Narración','La luz violeta cruzaba el bosque. A lo lejos, se oía el río.'),('Dicción','Tres tristes tigres tragan trigo en un trigal.')]:
            box,l=card();l.addLayout(row(label(title,'head'),1,btn('Usar frase',lambda t=text:self.phrase(t))));l.addWidget(label(text,'muted',True));p.addWidget(box)
        p.addStretch()
    def phrase(self,t):self.text.setPlainText(t);self.page(0)
    def settings(self):
        p=self.pages[4];box,l=card();p.addWidget(box)
        l.addWidget(label('Reproducción local','head'))
        self.auto=QCheckBox('Reproducir al terminar de generar');self.auto.setChecked(self.opts.get('auto',True));l.addWidget(self.auto)
        self.auto.toggled.connect(lambda v:write(self.options,{'auto':v}))
        l.addWidget(label('Kokoro ONNX  ·  CPU  ·  WAV mono a 24 kHz\nTono con Rubber Band. Reproducción por PipeWire.','muted',True))
        box,l=card();p.addWidget(box);l.addWidget(label('Voz de Rory Assistant','head'))
        self.live=label('','muted',True);l.addWidget(self.live)
        self.undo=combo();l.addWidget(self.undo)
        l.addLayout(row(btn('Actualizar',self.backups),btn('Restaurar respaldo',self.restore),1))
        l.addWidget(label('Cada aplicación guarda los ajustes de síntesis anteriores. Restaurar también crea un respaldo. La voz original del editor es Dora y puede diferir de tu voz habitual en Rory.','muted',True))
        p.addStretch()
    def backups(self):
        self.undo.clear()
        for f in sorted(rory.BACKUPS.glob('*.json'),reverse=True):
            self.undo.addItem(f.stem[:19].replace('_','   '),f)
        try:
            d=rory.snapshot();v=d['voice'];self.live.setText('Selección actual   ·   '+((d['studio'] or {}).get('voice',v['voice']) if v['voice']=='ef_dora' else v['voice'])+'   /   '+v['tts_mode'])
        except Exception:self.live.setText('Rory no está disponible. El editor sigue funcionando sin conexión.')
    def restore(self):
        path=self.undo.currentData()
        if not path:return self.alert('Aún no hay respaldos.')
        if QMessageBox.question(self,'Restaurar','¿Recuperar la configuración de síntesis elegida?')==QMessageBox.Yes:
            try:rory.change(restore=path);self.backups()
            except Exception as e:self.alert(e)
    def apply(self):
        p=self.values()
        question='¿Activar la voz del editor en modo local? Se respaldarán los ajustes de síntesis anteriores.'
        if not FULL and any(p[k]!=DORA[k] for k in ['pitch','sentence','clause','normalize']):
            question='Rory admite Dora, velocidad y volumen. El tono, las pausas y la normalización quedan en Studio. ¿Aplicar solo la velocidad y el volumen a Dora?'
            p=dict(DORA,speed=p['speed'],volume=p['volume'])
        if QMessageBox.question(self,'Aplicar a Rory',question)!=QMessageBox.Yes:return
        try:
            rory.change(p,full=FULL);self.route.setText('Voz aplicada en Rory. Puedes revertirla en Ajustes.')
        except Exception as e:self.alert(e)
    def alert(self,e):QMessageBox.warning(self,'Rory Voice Studio',str(e))
    def display(self,key=None):
        now=profile_key(self.values(),self.text.toPlainText().strip())
        self.pcm=self.cache.get(key or now,b'')
        self.wave.setpcm(self.pcm)
        self.duration.setText(('A   ·   ' if key and key!=now else '')+f'{len(self.pcm)/48000:.2f} s' if self.pcm else '24 kHz')
        self.status.setText('Muestra lista' if self.pcm else 'Genera una muestra para ver su forma de onda.')
        for b in [self.wav,self.playbutton]:b.setEnabled(bool(self.pcm))
    def render(self,original=False,listen=False):
        if self.busy:return
        self.stop()
        text=self.text.toPlainText().strip()
        if not 1<=len(text)<=4000:return self.alert('Escribe de 1 a 4000 caracteres.')
        p=DORA if original else self.values();self.key=profile_key(p,text)
        if listen and self.key in self.cache:
            self.display(self.key);self.play();return
        self.listen=listen or self.auto.isChecked()
        self.initial=profile_key(self.values(),text)
        self.buffer=bytearray();self.start=time.monotonic();self.setbusy(True)
        if self.proc is None:
            q=QProcess(self);self.proc=q
            q.readyReadStandardOutput.connect(lambda:self.receive(q))
            q.finished.connect(lambda:self.exited(q))
            q.errorOccurred.connect(lambda err:self.exited(q) if err==QProcess.FailedToStart else None)
            q.start('/usr/bin/unshare',['-rn','--','nice','-n','8',str(ROOT/'venv/bin/python'),'-IB',str(BASE/'worker.py'),'studio','2'])
        self.proc.write((json.dumps(dict(text=text,profile=p))+'\n').encode())
    def setbusy(self,v):
        self.busy=v;self.progress.setVisible(v)
        for b in (self.generate,self.a,self.b,self.playbutton,self.wav):b.setEnabled(not v)
        self.generate.setText('Generando…' if v else '✦   Generar audio')
    def receive(self,q):
        if self.proc!=q or not self.busy:return
        self.buffer.extend(bytes(q.readAllStandardOutput()))
        if b'\n' not in self.buffer:return
        i=self.buffer.index(10);header=json.loads(self.buffer[:i])
        if len(self.buffer)<i+1+header['bytes']:return
        self.setbusy(False)
        if 'error' in header:
            self.display();self.status.setText('No se pudo generar · '+header['error']);return
        self.cache[self.key]=bytes(self.buffer[i+1:])
        while len(self.cache)>6:self.cache.pop(next(iter(self.cache)))
        if self.initial!=profile_key(self.values(),self.text.toPlainText().strip()):
            self.display();self.status.setText('Los parámetros cambiaron. Genera la nueva versión.');return
        self.display(self.key)
        if self.listen:self.play()
    def exited(self,q):
        if self.proc==q:
            self.proc=None;self.setbusy(False);self.display()
            self.status.setText('El motor se cerró. Verifica Kokoro y los permisos de unshare.')
        q.deleteLater()
    def play(self):
        if not self.pcm:return
        self.stopplayer();path=Path(self.temp.name)/'preview.wav';savewav(path,self.pcm)
        q=QProcess(self);self.player=q;self.playtime=time.monotonic()
        def finished(code):
            if self.player==q:
                self.player=None;self.wave.pos=0;self.wave.update()
                self.status.setText('Reproducción terminada' if code==0 else 'No se pudo reproducir. Revisa PipeWire.')
            q.deleteLater()
        q.finished.connect(finished);q.start('/usr/bin/pw-play',[str(path)])
        self.status.setText('Reproduciendo…')
    def tick(self):
        if self.player and self.pcm:
            self.wave.pos=min(1,(time.monotonic()-self.playtime)*48000/len(self.pcm));self.wave.update()
        if self.busy:self.status.setText(f'Síntesis local   ·   {time.monotonic()-self.start:.1f} s')
    def stopplayer(self):
        if self.player:
            q,self.player=self.player,None;q.kill();q.waitForFinished(500)
    def stop(self):
        self.stopplayer();self.wave.pos=0;self.wave.update()
        if self.busy:
            q,self.proc=self.proc,None;self.setbusy(False);q.kill();q.waitForFinished(500);self.display()
        self.status.setText('Detenido')
    def wavsave(self):
        f=QFileDialog.getSaveFileName(self,'Guardar muestra','Rory.wav','Audio WAV (*.wav)')[0]
        if f:
            try:savewav(f,self.pcm);self.status.setText('Muestra WAV guardada')
            except Exception as e:self.alert(e)
    def closeEvent(self,event):
        self.stop()
        if self.proc:
            q,self.proc=self.proc,None;q.kill();q.waitForFinished(1000)
        self.temp.cleanup();event.accept()

def app():
    a=QApplication(sys.argv);a.setApplicationName('Rory Voice Studio');a.setDesktopFileName('rory-voice-studio')
    a.setStyle('Fusion');a.setStyleSheet((BASE/'theme.qss').read_text().replace('ARROW',str(BASE/'arrow.svg')).replace('TICK',str(BASE/'tick.svg')))
    return a
if __name__=='__main__':
    application=app()
    from PySide6.QtNetwork import QLocalServer, QLocalSocket
    name=str(Path(os.environ.get('XDG_RUNTIME_DIR',str(DATA)))/'rory-studio-ui.sock')
    client=QLocalSocket();client.connectToServer(name)
    if client.waitForConnected(300):
        client.disconnectFromServer();sys.exit(0)
    server=QLocalServer();server.setSocketOptions(QLocalServer.UserAccessOption)
    QLocalServer.removeServer(name)
    if not server.listen(name):sys.exit(server.errorString())
    window=Studio()
    def show_again():
        server.nextPendingConnection().deleteLater()
        window.showNormal();window.raise_();window.activateWindow()
    server.newConnection.connect(show_again)
    window.show();sys.exit(application.exec())
