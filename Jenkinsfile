def JENKINS_DIR = env.JENKINS_HOME ?: '/var/lib/jenkins'
def FIND_WS = """
def base = new File('${JENKINS_DIR}/workspace')
def name = '${env.JOB_NAME}'
def ws = (base.listFiles() ?: []).findAll { d ->
    d.isDirectory() && (d.name == name || d.name ==~ (name + '@[0-9]+')) &&
    (new File(d, 'Linux').isDirectory() || new File(d, 'Windows').isDirectory())
}.max { it.lastModified() }
"""

def OS_SCRIPT = FIND_WS + '''
if (!ws) return ['(run the job once to load the repository)']
return ws.listFiles().findAll { it.isDirectory() && it.name in ['Linux', 'Windows'] }*.name.sort()
'''

def SERVICE_SCRIPT = FIND_WS + '''
if (!ws || !OS) return []
def dir = new File(ws, OS)
return (dir.listFiles() ?: []).findAll { it.isDirectory() && !(it.name in ['common', 'files']) && !it.name.contains('@') }*.name.sort()
'''

def TEMPLATE_SCRIPT = FIND_WS + '''
if (!ws || !OS || !SERVICE) return []
def dir = new File(ws, OS + '/' + SERVICE)
return (dir.listFiles() ?: []).findAll { it.isFile() && it.name.endsWith('.pkr.hcl') }*.name.sort().collect { it + ':selected' }
'''

def choiceScript(String body) {
    return [$class: 'GroovyScript',
            script: [classpath: [], sandbox: false, script: body],
            fallbackScript: [classpath: [], sandbox: false, script: "return ['(script error - see In-process Script Approval)']"]]
}

properties([
    parameters([
        [$class: 'ChoiceParameter', name: 'OS', choiceType: 'PT_SINGLE_SELECT', filterable: false,
         description: 'OS family — папки в корені репозиторію', randomName: 'choice-parameter-os',
         script: choiceScript(OS_SCRIPT)],
        [$class: 'CascadeChoiceParameter', name: 'SERVICE', choiceType: 'PT_SINGLE_SELECT', filterable: false,
         description: 'FTP-сервер — папки в <OS>/', referencedParameters: 'OS', randomName: 'choice-parameter-service',
         script: choiceScript(SERVICE_SCRIPT)],
        [$class: 'CascadeChoiceParameter', name: 'TEMPLATE', choiceType: 'PT_CHECKBOX', filterable: false,
         description: 'Шаблони Packer у <OS>/<SERVICE>/ (можна кілька — збираються паралельно)',
         referencedParameters: 'OS,SERVICE', randomName: 'choice-parameter-template',
         script: choiceScript(TEMPLATE_SCRIPT)],
        booleanParam(name: 'PUSH_TO_GITHUB', defaultValue: true, description: 'Комітити builds/ami-history.tsv і робити push'),
    ])
])

def selectedTemplates() {
    def result = [:]
    (params.TEMPLATE ?: '').split(',').collect { it.trim() }.findAll { it }.each { file ->
        def name = params.SERVICE.toLowerCase().replaceAll('[^a-z0-9]', '') + '-' + file.replace('.pkr.hcl', '')
        result[name] = "${params.OS}/${params.SERVICE}/${file}"
    }
    return result
}

def withPackerCreds(Closure body) {
    withCredentials([
        usernamePassword(credentialsId: 'aws-packer',
                         usernameVariable: 'PKR_VAR_access_key',
                         passwordVariable: 'PKR_VAR_secret_key'),
        string(credentialsId: 'windows-build-password', variable: 'PKR_VAR_winrm_password'),
    ]) {
        body()
    }
}

def runPacker(String path, String command, String logName = '') {
    def folder = path.substring(0, path.lastIndexOf('/'))
    def file   = path.substring(path.lastIndexOf('/') + 1)
    def tee    = logName ? "2>&1 | tee \"\${WORKSPACE}/logs/${logName}.log\"" : ''
    dir(folder) {
        withPackerCreds {
            sh """#!/bin/bash
                set -euo pipefail
                packer ${command} ${file} ${tee}
            """
        }
    }
}

pipeline {
    agent any

    options {
        skipDefaultCheckout()
        timestamps()
        timeout(time: 4, unit: 'HOURS')
        disableConcurrentBuilds()
    }

    environment {
        CHECKPOINT_DISABLE = '1'
    }

    stages {
        stage('Checkout') {
            steps {
                script {
                    def scmVars = checkout scm
                    env.REPO_URL = scmVars.GIT_URL
                }
                sh 'git log -1 --oneline && packer version && rm -rf logs && mkdir -p logs'
            }
        }

        stage('Parameters') {
            steps {
                script {
                    def templates = selectedTemplates()
                    if (!params.OS || !params.SERVICE || templates.isEmpty()) {
                        echo 'Nothing selected: parameters are registered, run "Build with Parameters".'
                        currentBuild.result = 'NOT_BUILT'
                        env.SKIP_BUILD = '1'
                    } else {
                        echo "OS=${params.OS} SERVICE=${params.SERVICE}"
                        templates.each { name, path -> echo "  ${name}: ${path}" }
                    }
                }
            }
        }

        stage('Packer init') {
            when { expression { env.SKIP_BUILD != '1' } }
            steps {
                script {
                    selectedTemplates().each { name, path -> runPacker(path, 'init') }
                }
            }
        }

return (dir.listFiles() ?: []).findAll { it.isDirectory() && !(it.name in ['common', 'files']) && !it.name.contains('@') }*.name.sort()        stage('Validate') {
            when { expression { env.SKIP_BUILD != '1' } }
            steps {
                script {
                    selectedTemplates().each { name, path ->
                        catchError(buildResult: 'SUCCESS', stageResult: 'SUCCESS') {
                            runPacker(path, 'fmt -check -diff')
                        }
                        runPacker(path, 'validate')
                    }
                }
            }
        }

        stage('Build') {
            when { expression { env.SKIP_BUILD != '1' } }
            steps {
                script {
                    def branches = [:]
                    selectedTemplates().each { name, path ->
                    branches[name] = {
                         stage(name) {
                             catchError(buildResult: 'FAILURE', stageResult: 'FAILURE') {
                                   runPacker(path, 'build -color=false -timestamp-ui', name)
                             }
                         }
                    }
                    branches.failFast = false
                    parallel branches
                }
            }
        }

        stage('Copy to builds/') {
            when { expression { env.SKIP_BUILD != '1' } }
            steps {
                sh '''#!/bin/bash
                    set -euo pipefail
                    shopt -s nullglob
                    mkdir -p builds
                    for f in logs/*.log; do
                      name="$(basename "$f" .log)"
                      ami="$(grep -oE 'eu-north-1: ami-[0-9a-f]+' "$f" | tail -1 | cut -d' ' -f2 || true)"
                      versions="$(grep -oE 'BUILD_SUMMARY [^[:cntrl:]]+' "$f" | grep -v "'$" | tail -1 | cut -d' ' -f2- || true)"
                      if [ -n "$ami" ]; then
                        printf '%s\\tbuild #%s\\t%s\\t%s\\t%s\\n' "$(date '+%Y-%m-%d %H:%M')" "$BUILD_NUMBER" "$name" "$ami" "$versions" \\
                          | tee -a builds/ami-history.tsv
                      fi
                    done
                '''
            }
        }

        stage('Push to GitHub') {
            when { expression { env.SKIP_BUILD != '1' && params.PUSH_TO_GITHUB } }
            steps {
                withCredentials([usernamePassword(credentialsId: 'github-token',
                                                  usernameVariable: 'GIT_USER',
                                                  passwordVariable: 'GIT_TOKEN')]) {
                    sh '''#!/bin/bash
                        set -euo pipefail
                        git config user.name  "Jenkins"
                        git config user.email "jenkins@localhost"
                        git add builds/ami-history.tsv 2> /dev/null || true
                        if git diff --cached --quiet; then
                          echo "Нових AMI немає"
                          exit 0
                        fi
                        git commit -m "Jenkins build #${BUILD_NUMBER}: AMI list [skip ci]"
                        AUTH_URL="https://${GIT_USER}:${GIT_TOKEN}@${REPO_URL#https://}"
                        git fetch "$AUTH_URL" main
                        git rebase FETCH_HEAD
                        git push "$AUTH_URL" HEAD:main
                    '''
                }
            }
        }
    }

    post {
        always {
            archiveArtifacts artifacts: 'logs/*.log', allowEmptyArchive: true
        }
    }
}
