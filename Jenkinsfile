pipeline {
  agent { label 'ecs-agent' }
  options {
    disableConcurrentBuilds()
    timeout(time: 30, unit: 'MINUTES')
  }
  environment {
    AWS_REGION = 'us-east-1'
  }
  stages {
    stage('Test') {
      steps {
        dir('backend') {
          sh 'npm ci && npm test'
        }
      }
    }
    stage('SonarQube analysis') {
      steps {
        withSonarQubeEnv('sonarqube') {
          sh 'sonar-scanner'
        }
      }
    }
    stage('Quality gate') {
      steps {
        timeout(time: 5, unit: 'MINUTES') {
          waitForQualityGate abortPipeline: true
        }
      }
    }
    stage('Scan code and secrets') {
      steps {
        sh 'trivy fs --scanners vuln,secret --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 --skip-dirs "**/node_modules" .'
      }
    }
    stage('Build images') {
      steps {
        script {
          env.TAG = env.GIT_COMMIT.take(7)
          env.REGISTRY = sh(script: 'aws sts get-caller-identity --query Account --output text', returnStdout: true).trim() + ".dkr.ecr.${env.AWS_REGION}.amazonaws.com"
        }
        sh 'docker build --pull -t $REGISTRY/shopkart-backend:$TAG backend'
        sh 'docker build --pull -t $REGISTRY/shopkart-frontend:$TAG frontend'
      }
    }
    stage('Scan images') {
      steps {
        sh '''
          for app in backend frontend; do
            trivy image --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 $REGISTRY/shopkart-$app:$TAG
          done
        '''
      }
    }
    stage('Push to ECR') {
      when { anyOf { branch 'develop'; branch 'main' } }
      steps {
        sh '''
          aws ecr get-login-password | docker login -u AWS --password-stdin $REGISTRY
          docker push $REGISTRY/shopkart-backend:$TAG
          docker push $REGISTRY/shopkart-frontend:$TAG
        '''
      }
    }
    stage('Deploy to staging') {
      when { branch 'develop' }
      steps {
        sh 'aws eks update-kubeconfig --name shopkart && bash k8s/deploy.sh staging $TAG'
      }
    }
    stage('Deploy to production') {
      when { branch 'main' }
      steps {
        timeout(time: 15, unit: 'MINUTES') {
          input message: "Deploy ${env.TAG} to production?", ok: 'Deploy'
        }
        sh 'aws eks update-kubeconfig --name shopkart && bash k8s/deploy.sh prod $TAG'
      }
    }
  }
}
